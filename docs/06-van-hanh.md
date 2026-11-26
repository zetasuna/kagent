# 06 — Vận hành

> Trạng thái: ⬜ dàn ý · Nguồn chính: `operations/*`, `reference/versions`. Lab: 35, 53, 54

## Phiên bản và nâng cấp (IN-04)
- Chỉ bản mới nhất được hỗ trợ; nâng theo thứ tự CRD → Substrate → kagent (`operations/upgrade`)
- Không nâng Substrate tách khỏi kagent: checkpoint hỏng âm thầm (`reference/versions`)
- Theo dõi bản mới: `scripts/snapshot-upstream.sh` + diff `upstream/`

## Database và độ sẵn sàng (IN-07, OP-02)
- Dev DB: 1 pod + 1 PVC, không HA; nhiều replica controller không giúp gì nếu DB chết
- PostgreSQL ngoài: role, schema, pgvector, migration (`kagent db migrate`, `skipMigrations`)

## Node và WorkerPool (RT-06, RT-07)
- Xoá pod worker an toàn (drain ≤ 30 phút trong grace period 3600 giây)
- Node auto-upgrade, spot/preemptible: Actor đang thức bị crash
- Scale-down WorkerPool làm kẹt Session
- Sizing: docs chưa có số khuyến nghị, chưa có autoscaling chính thức (`operations/tune-agent-substrate`)

## Snapshot storage (RT-04)
- Nơi lưu (`harnesses.snapshotLocation`), dung lượng PVC `rustfs-data`, giữ lại khi gỡ

## Session (SE-02)
- `idleTtl` (mặc định 7 ngày) — mỗi Session giữ bản ghi DB và ghim một revision

## Xoay API key (OP-03)
- Cập nhật Secret rồi restart egress gateway; Secret do Helm tạo thì xoay qua Helm

## Gỡ cài đặt (IN-06)
- Thứ tự, finalizer, PVC giữ lại

## Theo dõi
- Trace, metrics, telemetry Substrate: lab 52
- Debug theo status condition: `operations/debug` — lab 54

## Checklist vận hành
- [ ] PostgreSQL ngoài, có backup
- [ ] Node pool của worker: tắt auto-upgrade, không dùng spot cho agent quan trọng
- [ ] Theo dõi capacity WorkerPool
- [ ] Quy trình xoay key có bước restart egress gateway
