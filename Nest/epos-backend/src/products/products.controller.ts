import { Body, Controller, Get, Param, Patch, Post, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Roles } from '../auth/decorators/roles.decorator';
import { CurrentUser } from '../auth/decorators/current-user.decorator';
import type { CurrentUserPayload } from '../auth/decorators/current-user.decorator';
import { ListStatusQueryDto } from '../common/dto/list-status-query.dto';
import { ShowPricesToGudang } from '../common/interceptors/hide-prices.interceptor';
import { ProductsService } from './products.service';
import { NotificationsService } from '../notifications/notifications.service';
import { CreateProductDto } from './dto/create-product.dto';
import { UpdateProductDto } from './dto/update-product.dto';

@UseGuards(JwtAuthGuard, RolesGuard)
@ShowPricesToGudang()
@Controller('products')
export class ProductsController {
  constructor(
    private readonly products: ProductsService,
    private readonly notifications: NotificationsService,
  ) {}

  // Gudang sama dengan admin (2026-12-03): harga ikut dan produk langsung aktif. Admin tetap dikabari sebagai info.
  @Roles('admin', 'gudang')
  @Post()
  async create(@Body() dto: CreateProductDto, @CurrentUser() user: CurrentUserPayload) {
    const created = await this.products.create(dto, user.sub);
    if (user.role !== 'admin') {
      void this.notifications.notifyRoles(['admin'], {
        title: 'Produk Baru dari Gudang',
        body: `${created.name} ditambahkan oleh gudang.`,
        type: 'produk_baru',
      });
    }
    return created;
  }

  @Get()
  findAll(@Query() query: ListStatusQueryDto) {
    return this.products.findAll(query.status);
  }

  @Get(':id')
  findOne(@Param('id') id: string) {
    return this.products.findOne(id);
  }

  // `?includePair=1` (Paket AC Split, 2026-09-30) — ikut nyertain batch
  // produk pasangannya (Indoor <-> Outdoor), lihat ProductsService.findBatches.
  @Get(':id/batches')
  findBatches(
    @Param('id') id: string,
    @CurrentUser() user: CurrentUserPayload,
    @Query('includePair') includePair?: string,
  ) {
    // buyPrice (harga modal) untuk admin dan gudang (2026-12-03). Kasir juga manggil ini dari
    // dialog pilih batch di POS, margin gak boleh bocor ke kasir/teknisi.
    return this.products.findBatches(
      id,
      includePair === '1' || includePair === 'true',
      user.role === 'admin' || user.role === 'gudang',
    );
  }

  // Daftar unit fisik + QR (tampilan "Per Unit" di detail produk). Token QR
  // hanya untuk admin & gudang, sama seperti cetak label.
  @Roles('admin', 'gudang')
  @Get(':id/units')
  findUnits(
    @Param('id') id: string,
    @Query('includePair') includePair?: string,
    @Query('status') status?: string,
  ) {
    const allowed = ['di_gudang', 'reserved', 'keluar', 'semua'] as const;
    const picked = allowed.find((s) => s === status) ?? 'di_gudang';
    return this.products.findUnits(id, includePair === '1' || includePair === 'true', picked);
  }

  // Gudang sama dengan admin (2026-12-03): semua isian, harga, dan status.
  @Roles('admin', 'gudang')
  @Patch(':id')
  update(
    @Param('id') id: string,
    @Body() dto: UpdateProductDto,
    @CurrentUser() user: CurrentUserPayload,
  ) {
    return this.products.update(id, dto, user.sub);
  }
}
