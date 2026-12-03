import { requireSession } from '@/lib/server-api';
import { ProductDetailClient } from './product-detail-client';

export default async function ProductDetailPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const { user } = await requireSession();
  // Gudang sama dengan admin di halaman produk (keputusan 2026-12-03).
  const canManage = user.role === 'admin' || user.role === 'gudang';
  return <ProductDetailClient productId={id} isAdmin={canManage} />;
}
