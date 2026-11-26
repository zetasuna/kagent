# Lab 23 — Skills và plugins

> Trạng thái: ⬜ chưa làm · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Build một skill, đẩy lên registry OCI (pin digest), gắn vào AgentTemplate
- Thử nguồn `git`: xác nhận agent không Ready như docs cảnh báo
- Đóng gói skill thành plugin định dạng Claude; thử giới hạn kích thước

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-08`, `TL-09` · Use case: UC03

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Nguồn `git`/`bucket.s3` làm agent kẹt `GoldenActorCrashed` ở 1.0.1 (kagent#3435 chưa merge) | `_assets/snippets/artifact-sources.md` | 📄 |
| 2 | Nguồn OCI phải pin digest, tag bị từ chối | `_assets/snippets/artifact-sources.md` | 📄 |
| 3 | Plugin > 10.000 entry hoặc > 100 MB bị từ chối | `skills-and-mcp/plugins#plugin-limits` | 📄 |
| 4 | Tối đa 29 image OCI cho cả cây subagent | `_assets/snippets/artifact-sources.md` | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `skills-and-mcp/skills`
- `skills-and-mcp/plugins`
- `examples/skills`

## Chuẩn bị
- Registry OCI đẩy được (ghcr.io cá nhân hoặc registry trong homelab)
- `oras` hoặc docker/podman

## Các bước
1. ...

## Kết quả
- Quan sát thực tế; lưu output/log/ảnh vào `evidence/` và trỏ tới đây

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
-

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|

## Rút ra
- Cập nhật `docs/` nào, dòng nào trong ma trận, use case nào

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f manifests/
```
