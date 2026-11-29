# Lab 14 — Vòng đời Session

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Tạo, đổi tên, đọc, liệt kê, xoá Session bằng CLI và gRPC API
- Chia sẻ Session bằng token: có và không có `ttl`, người cầm token làm được gì, thu hồi
- Giới hạn của operator: `shareMaxTtl`; Session nhàn rỗi bị dọn sau `idleTtl`

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `SE-01`, `SE-02`, `SE-03`, `IF-06`, `SC-03` · Use case: UC04, UC05

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | CLI không có lệnh đổi tên/chia sẻ Session; phải dùng gRPC `SessionService` | `agents/share-a-session`, `reference/cli/*` | A, B | 📄 |
| 2 | Session chỉ hiện với người tạo (creator scoping) | `about/substrate-runtime/identity#creator-ownership` | A | 📄 |
| 3 | `shareMaxTtl` mặc định `0s` → share không đặt `ttl` thì **không hết hạn** (`expiresAt` trống) | `agents/share-a-session#bound-the-lifetime-with-ttl` | B | 📄 |
| 4 | Share chỉ cho **đọc**: người cầm token đọc được task, không gửi được tin nhắn | `agents/share-a-session` | B | 📄 |
| 5 | Ở chế độ `insecure`, tự khai danh tính chủ Session là đọc được, **không cần token** | `agents/share-a-session` (cảnh báo) | B | 📄 |
| 6 | Thu hồi share thì token hết tác dụng; share có `ttl` hết hạn thì token tra không thấy | `agents/share-a-session` | B | 📄 |
| 7 | `shareMaxTtl` dương: từ chối `ttl` lớn hơn, và tự gán `ttl` khi client bỏ trống | `agents/share-a-session` | C | 📄 |
| 8 | Session nhàn rỗi quá `idleTtl` bị xoá (quét theo `expirationInterval`, mặc định 1 phút); xoá Session thì xoá luôn share | `operations/operational-considerations#expire-idle-sessions` | C | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/share-a-session`, `operations/operational-considerations#expire-idle-sessions`, `examples/a2a-agents`
- Proto `SessionService` ở tag v1.0.1: <https://github.com/kagent-dev/kagent/blob/v1.0.1/proto/kagent/api/v1/sessions.proto>

## Chuẩn bị
- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0` (script bật sẵn `grpcReflection` cho grpcurl). Chỉ cần key Gemini.
- Cài grpcurl (một lần): `sudo dnf install -y grpcurl` — kiểm tra: `grpcurl -version` (1.9.4)
- **Terminal 1** — để chạy suốt lab (bước C restart controller → chạy lại lệnh này):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/14-vong-doi-session/manifests
  ms() { date +%s%3N; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Liệt kê task của một Session qua A2A, với danh tính và (tuỳ chọn) token chia sẻ: doc <session> <user> [token]
  # (dùng mảng cho header để chạy đúng cả zsh lẫn bash; in nguyên văn nếu không phải JSON có tasks)
  doc() { local h=(-H 'A2A-Version: 1.0' -H "x-user-id: $2") out; [ -n "$3" ] && h+=(-H "x-share-token: $3")
          out=$(grpcurl -plaintext "${h[@]}" -d '{"tenant":"kagent/lab14-agent","contextId":"'"$1"'"}' localhost:8083 lf.a2a.v1.A2AService/ListTasks 2>&1)
          if echo "$out" | jq -e '.tasks' >/dev/null 2>&1; then echo "doc duoc $(echo "$out" | jq '.tasks | length') task"; else echo "$out" | head -3; fi; }
  ```
  `doc` in `doc duoc N task`, hoặc nguyên văn phản hồi: `{}` nghĩa là 0 task; dòng `ERROR:` là bị từ chối.
  Danh tính: CLI và grpcurl mặc định là `admin@kagent.dev` (auth `insecure`); `x-user-id` đổi danh tính.

## Các bước
Chạy **theo thứ tự**: B và C dùng agent và Session của A.

### A — Tạo, đọc, đổi tên, liệt kê
```bash
kubectl apply -f $M/01-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab14-agent --timeout=300s
t=$(ms); SID=$(kagent agent session create --agent lab14-agent -o json | jq -r '.session.id'); echo "tao sau $(( $(ms) - t )) ms: $SID"
kagent agent invoke --session "$SID" --task "Remember the number 42. Reply OK."
kagent agent session get "$SID" -o json | jq '.session'
# Đổi tên: CLI không có lệnh → gRPC
grpcurl -plaintext -d '{"sessionId":"'"$SID"'","name":"Lab 14 - phien thu"}' localhost:8083 kagent.api.v1.SessionService/UpdateSessionName
grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/GetSession | jq '.session | {id, name, creator, state, createdAt, updatedAt}'
# Creator scoping
kagent agent session list
kagent agent session list --user-id khach@example.com
grpcurl -plaintext -H 'x-user-id: khach@example.com' -d '{"allCreators":true}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq '[.sessions[]? | {id, creator, name}]'
```
Mong đợi:
- Session tạo sau khoảng 100 ms; `session get` in các trường `id`, `creator` = `admin@kagent.dev`, `state`…
- Sau `UpdateSessionName`: `name` = `Lab 14 - phien thu` (nhận định 1)
- `list` với `admin`: thấy `$SID`; với `khach@example.com`: **trống** (nhận định 2)
- `ListSessions` với `allCreators:true` dưới danh tính `khach`: ghi lại thấy gì — authorizer bản OSS cho phép mọi thao tác,
  nên nhiều khả năng `khach` thấy cả Session của `admin` (liên quan UC05, lab 50)

### B — Chia sẻ Session
```bash
# 1. Share KHÔNG đặt ttl (shareMaxTtl đang là mặc định 0s)
S1=$(grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/CreateSessionShare)
echo "$S1" | jq '.share'
TOKEN1=$(echo "$S1" | jq -r '.token'); SHARE1=$(echo "$S1" | jq -r '.share.id')
# 2. Ai đọc được Session?
doc "$SID" khach@example.com "$TOKEN1"     # người lạ CÓ token
doc "$SID" khach@example.com               # người lạ KHÔNG token
doc "$SID" admin@kagent.dev                # tự khai là chủ Session, không token
# 3. Người cầm token thử GỬI tin nhắn
grpcurl -plaintext -H 'A2A-Version: 1.0' -H 'x-user-id: khach@example.com' -H "x-share-token: $TOKEN1" \
  -d '{"tenant":"kagent/lab14-agent","message":{"messageId":"'"$(uuidgen)"'","role":"ROLE_USER","contextId":"'"$SID"'","parts":[{"text":"Hello"}]}}' \
  localhost:8083 lf.a2a.v1.A2AService/SendMessage
# 4. Liệt kê rồi thu hồi share
grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/ListSessionShares
grpcurl -plaintext -d '{"shareId":"'"$SHARE1"'"}' localhost:8083 kagent.api.v1.SessionService/RevokeSessionShare
doc "$SID" khach@example.com "$TOKEN1"     # sau khi thu hồi
# 5. Share CÓ ttl 30 giây
S2=$(grpcurl -plaintext -d '{"sessionId":"'"$SID"'","ttl":"30s"}' localhost:8083 kagent.api.v1.SessionService/CreateSessionShare)
echo "$S2" | jq '.share'; TOKEN2=$(echo "$S2" | jq -r '.token')
doc "$SID" khach@example.com "$TOKEN2"     # còn hạn
sleep 35
doc "$SID" khach@example.com "$TOKEN2"     # đã hết hạn
grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/ListSessionShares
```
Mong đợi:
- (1) `.share` có `id`, `sessionId`, `createdAt` và **không có `expiresAt`** (nhận định 3); `token` chỉ trả về một lần này
- (2) `khach` + token: `doc duoc 1 task`; `khach` không token: không đọc được (lỗi `NOT_FOUND`/`TaskNotFound` hoặc 0 task);
  `admin@kagent.dev` không token: **đọc được** — `insecure` không phải ranh giới (nhận định 5)
- (3) Gửi tin nhắn bằng token bị **từ chối** (ghi nguyên văn lỗi) (nhận định 4)
- (4) `ListSessionShares` có 1 share; sau `Revoke` thì token không đọc được nữa (nhận định 6)
- (5) `expiresAt` = `createdAt` + 30 s; đọc được ngay, sau 35 s thì không; share hết hạn **vẫn hiện** trong `ListSessionShares`

### C — Giới hạn của operator và Session nhàn rỗi
Đổi cấu hình (controller restart → chạy lại port-forward ở terminal 1 khi nó báo mất kết nối):
```bash
helm upgrade kagent oci://ghcr.io/kagent-dev/kagent/helm/kagent --version 1.0.1 -n kagent --reuse-values \
  --set config.sessions.idleTtl=120s --set config.sessions.expirationInterval=15s --set config.sessions.shareMaxTtl=300s
kubectl -n kagent rollout status deploy/kagent-controller --timeout=300s
kubectl -n kagent get configmap kagent-controller -o jsonpath='{.data.controller\.yaml}' | yq '.sessions'
```
Sau khi chạy lại port-forward:
```bash
# shareMaxTtl = 300s
grpcurl -plaintext -d '{"sessionId":"'"$SID"'","ttl":"3600s"}' localhost:8083 kagent.api.v1.SessionService/CreateSessionShare
grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/CreateSessionShare | jq '.share'
# idleTtl = 120s: Session mới, không hỏi gì, chờ tới khi bị xoá
SID2=$(kagent agent session create --agent lab14-agent -o json | jq -r '.session.id'); t=$(ms); echo "$SID2"
until ! kagent agent session get "$SID2" >/dev/null 2>&1; do sleep 5; done; echo "SID2 bi xoa sau $(( ($(ms) - t) / 1000 )) s"
kagent agent session list
grpcurl -plaintext -d '{"sessionId":"'"$SID"'"}' localhost:8083 kagent.api.v1.SessionService/ListSessionShares
```
Mong đợi (nhận định 7, 8):
- `ttl` 3600s bị từ chối (vượt 300s); không đặt `ttl` thì `expiresAt` = `createdAt` + 300 s
- `SID2` bị xoá sau khoảng 120–135 s (`idleTtl` + tối đa một lần quét 15 s)
- `SID` (nhàn rỗi từ lượt hỏi ở bước A) cũng biến mất khỏi `session list`; `ListSessionShares` của nó báo lỗi `NOT_FOUND`
  (xoá Session thì xoá share)

Trả cấu hình về như cũ (`idleTtl` 7 ngày, `shareMaxTtl` 0s) — chạy lại setup, script dùng values của repo:
```bash
source .env && ./scripts/kagent-setup.sh
```
Rồi chạy lại port-forward ở terminal 1.

## Kết quả
*(điền sau khi chạy — dán output vào `evidence/`)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
- Hết hạn nhàn rỗi giải phóng DB và revision ↔ người dùng quay lại sau `idleTtl` mất hội thoại (lịch sử A2A vẫn nằm trong Postgres)

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Tạo Session | bước A | | | |
| Session nhàn rỗi bị xoá (idleTtl 120 s, quét 15 s) | bước C | | | |

## Rút ra
- Cập nhật ma trận (SE-01, SE-02, SE-03, IF-06, SC-03), `docs/05-bao-mat.md` (share, insecure), UC04/UC05

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl -n kagent delete -f $M/01-agent.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Nếu chưa chạy lại setup ở cuối bước C: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
