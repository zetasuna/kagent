# Lab 14 — Vòng đời Session

> Trạng thái: ✅ xong · Ngày: 2026-11-29 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0, grpcurl 1.9.4 · Harness: `kagent` · Model: Gemini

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
| 1 | CLI không có lệnh đổi tên/chia sẻ Session; phải dùng gRPC `SessionService` | `agents/share-a-session`, `reference/cli/*` | A, B | ✅ đổi tên, chia sẻ, thu hồi đều qua `SessionService` (grpcurl) |
| 2 | Session chỉ hiện với người tạo (creator scoping) | `about/substrate-runtime/identity#creator-ownership` | A | ✅ `list` của `khach` trống — nhưng `ListSessions` với `allCreators: true` cho `khach` thấy cả Session của admin |
| 3 | `shareMaxTtl` mặc định `0s` → share không đặt `ttl` thì **không hết hạn** (`expiresAt` trống) | `agents/share-a-session#bound-the-lifetime-with-ttl` | B | ✅ không có `expiresAt` |
| 4 | Share chỉ cho **đọc**: người cầm token đọc được task, không gửi được tin nhắn | `agents/share-a-session` | B | ✅ đọc được 1 task; gửi tin → `PermissionDenied` (`UNAUTHORIZED`) |
| 5 | Ở chế độ `insecure`, tự khai danh tính chủ Session là đọc được, **không cần token** | `agents/share-a-session` (cảnh báo) | B | ✅ `x-user-id: admin@kagent.dev` đọc được, không cần token |
| 6 | Thu hồi share thì token hết tác dụng; share có `ttl` hết hạn thì token tra không thấy | `agents/share-a-session` | B | ✅ cả hai: `invalid or expired share token`; share hết hạn vẫn hiện trong `ListSessionShares`, share đã thu hồi thì không |
| 7 | `shareMaxTtl` dương: từ chối `ttl` lớn hơn, và tự gán `ttl` khi client bỏ trống | `agents/share-a-session` | C | ✅ `share ttl must not exceed 5m0s`; bỏ trống → `expiresAt` = +5 phút |
| 8 | Session nhàn rỗi quá `idleTtl` bị xoá (quét theo `expirationInterval`, mặc định 1 phút); xoá Session thì xoá luôn share | `operations/operational-considerations#expire-idle-sessions` | C | ✅ bị xoá sau 131 s và 136 s (idleTtl 120 s + quét 15 s + vòng hỏi 5 s); share của Session bị xoá theo |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/share-a-session`, `operations/operational-considerations#expire-idle-sessions`, `examples/a2a-agents`
- Proto `SessionService` ở tag v1.0.1: <https://github.com/kagent-dev/kagent/blob/v1.0.1/proto/kagent/api/v1/sessions.proto>

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0` (script bật sẵn `grpcReflection` cho grpcurl). Chỉ cần key Gemini.
- Cài grpcurl (một lần): `sudo dnf install -y grpcurl` — kiểm tra: `grpcurl -version` (1.9.4). Không có quyền `sudo` thì tải bản phát hành vào `.runs/grpcurl/` và kiểm checksum:
  ```bash
  mkdir -p .runs/grpcurl && cd .runs/grpcurl && V=1.9.4
  curl -fsSLo g.tgz https://github.com/fullstorydev/grpcurl/releases/download/v$V/grpcurl_${V}_linux_x86_64.tar.gz
  curl -fsSLo sums.txt https://github.com/fullstorydev/grpcurl/releases/download/v$V/grpcurl_${V}_checksums.txt
  grep linux_x86_64.tar.gz sums.txt | sed "s/grpcurl_${V}_linux_x86_64.tar.gz/g.tgz/" | sha256sum -c - && tar -xzf g.tgz grpcurl && rm -f g.tgz sums.txt
  cd ../.. && export PATH=$PWD/.runs/grpcurl:$PATH && grpcurl -version
  ```
- **Terminal 1** — **bắt buộc** cho grpcurl (gọi thẳng `localhost:8083`; riêng CLI `kagent` tự mở port-forward tạm nếu thiếu). Để chạy suốt lab; bước C restart controller → chạy lại lệnh này:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
  Terminal này in nhiều dòng `E… portforward.go… Error copying from remote stream to local connection … broken pipe` — vô hại (CLI/grpcurl đóng kết nối sớm, lệnh vẫn chạy đúng). Chỉ chạy lại khi lệnh port-forward đã **thoát** về dấu nhắc.

- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH      # grpcurl tải ở trên (vô hại nếu đã cài bằng dnf); kiểm tra: grpcurl -version
  M=labs/14-vong-doi-session/manifests
  ms() { date +%s%3N; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Liệt kê task của một Session qua A2A, với danh tính và (tuỳ chọn) token chia sẻ: doc <session> <user> [token]
  # (dùng mảng cho header để chạy đúng cả zsh lẫn bash; in nguyên văn nếu không phải JSON có tasks)
  doc() { local h=(-H 'A2A-Version: 1.0' -H "x-user-id: $2") out; [ -n "$3" ] && h+=(-H "x-share-token: $3")
          out=$(grpcurl -plaintext "${h[@]}" -d '{"tenant":"kagent/lab14-agent","contextId":"'"$1"'"}' localhost:8083 lf.a2a.v1.A2AService/ListTasks 2>&1)
          if echo "$out" | jq -e '.tasks' >/dev/null 2>&1; then echo "doc duoc $(echo "$out" | jq '.tasks | length') task"; else echo "$out" | head -3; fi; }
  ```
  `doc` in `doc duoc N task`, hoặc nguyên văn phản hồi: `{}` nghĩa là 0 task; dòng `ERROR:` là bị từ chối. Danh tính: CLI và grpcurl mặc định là `admin@kagent.dev` (auth `insecure`); `x-user-id` đổi danh tính.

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
- `ListSessions` với `allCreators:true` dưới danh tính `khach`: ghi lại thấy gì — authorizer bản OSS cho phép mọi thao tác, nên nhiều khả năng `khach` thấy cả Session của `admin` (liên quan UC05, lab 50)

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
- (2) `khach` + token: `doc duoc 1 task`; `khach` không token: không đọc được (lỗi `NOT_FOUND`/`TaskNotFound` hoặc 0 task); `admin@kagent.dev` không token: **đọc được** — `insecure` không phải ranh giới (nhận định 5)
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
- `SID2` bị xoá sau khoảng 120–140 s (`idleTtl` 120 s + tối đa một chu kỳ quét 15 s + tối đa 5 s chờ của vòng `until`)
- `SID` (nhàn rỗi từ lượt hỏi ở bước A) cũng biến mất khỏi `session list`; `ListSessionShares` của nó trả về rỗng (`{"page": {}}`, không báo lỗi) — xoá Session thì xoá share

Trả cấu hình về như cũ (`idleTtl` 7 ngày, `shareMaxTtl` 0s) — chạy lại setup, script dùng values của repo:

```bash
source .env && ./scripts/kagent-setup.sh
```

Rồi chạy lại port-forward ở terminal 1.

## Kết quả

Chạy 2026-11-29 trên kagent 1.0.1 / Substrate 1.0.0, grpcurl 1.9.4, lệnh nguyên văn — [evidence](evidence/2026-11-29-chay.txt).

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | Session tạo sau 103 ms; `session get` có `creator`, `preparedRevision`, `a2aAuthority` (`session-<id>.kagent.actors.resources.substrate.ate.dev`), `RUNTIME_STATE_READY`; đổi tên qua gRPC được; `list` của `khach` trống; `ListSessions` + `allCreators: true` dưới danh tính `khach` **thấy Session của admin** | ✅ |
| B | share không `ttl` → không có `expiresAt`; `khach` + token đọc 1 task, không token → `NotFound`, tự khai admin → đọc được; gửi tin bằng token → `PermissionDenied`; thu hồi / hết hạn 30 s → `invalid or expired share token`; share hết hạn vẫn được liệt kê | ✅ |
| C | `ttl` 3600 s → `share ttl must not exceed 5m0s`; bỏ trống → +5 phút; Session nhàn rỗi bị xoá sau **131 s**; `ListSessionShares` của Session đã xoá trả về rỗng (README ghi `NOT_FOUND` — đã sửa); setup trả cấu hình về mặc định trong 43 s | ✅ (một mong đợi phải sửa) |

**Vòng kiểm 1 — 2026-11-29**: trình chạy trích **nguyên văn mọi khối lệnh** của README, chạy tuần tự trong `zsh -i` với rc của máy này (noclobber, extendedglob, `cat`=`bat`), port-forward chạy nền — [evidence](evidence/2026-11-29-vong1.log). A–C và Dọn dẹp khớp Mong đợi trừ một số đo: `SID2` bị xoá sau **136 s**, README ghi 120–135 s → sửa thành 120–140 s (vòng `until` hỏi 5 s một lần). Session tạo 85 ms; mọi thông báo của share/ttl/thu hồi giống lần đầu; setup trả cấu hình về trong 42 s.

**Vòng kiểm 2 — 2026-11-29** (xác nhận, cùng cách chạy; cả chuỗi lab 10 → 14 từ cluster trống) — [evidence](evidence/2026-11-29-vong2.log): A–C và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: Session tạo 92 ms; `SID2` bị xoá sau 121 s (trong khoảng 120–140 s); mọi thông báo như vòng 1; setup trả cấu hình về trong 58 s.

**Vòng kiểm 3 — 2026-11-30** (chuỗi xác nhận lab 10 → 14, chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong3.log): A–C và Dọn dẹp khớp Mong đợi, không phải sửa gì: Session tạo 87 ms; mọi thông báo của share/ttl/thu hồi như vòng 1–2; `SID2` bị xoá sau 131 s.

**Vòng kiểm 4 — 2026-11-30** (vòng cuối của chuỗi xác nhận 10 → 14, `scripts/lab-check.py`) — [evidence](evidence/2026-11-30-vong4.log): A–C và Dọn dẹp khớp Mong đợi, không phải sửa gì: Session tạo 87 ms; `SID2` bị xoá sau 131 s.

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy, kèm cách đã xử lý. Loại: **hướng dẫn** (README sai/thiếu) · **script** · **sản phẩm** (kagent/docs) · **môi trường** (cluster, shell, provider) · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 29/11 lần đầu | Chuẩn bị | máy không có `grpcurl`, không dùng `sudo` | — | thêm khối tải bản phát hành 1.9.4 vào `.runs/grpcurl/`, có kiểm checksum | hướng dẫn |
| 29/11 lần đầu | C | `ListSessionShares` của Session đã xoá trả `{"page": {}}`, README ghi `NOT_FOUND` | đoán sai hành vi lúc soạn | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng kiểm 1 (đọc README trước khi chạy) | Chuẩn bị | `grpcurl` chỉ có trong `PATH` của terminal đã chạy khối tải → mở Terminal 2 mới thì `command not found` | `export PATH` nằm trong khối tải | thêm `export PATH=$PWD/.runs/grpcurl:$PATH` vào khối Terminal 2 | hướng dẫn |
| vòng kiểm 1 | C | `SID2` bị xoá sau 136 s, README ghi 120–135 s | vòng `until` chờ 5 s giữa hai lần hỏi | ghi 120–140 s kèm lý do | hướng dẫn (mong đợi) |
| vòng kiểm 1 | Terminal 1 | 64 dòng `E… Error copying from remote stream to local connection … broken pipe` | client (CLI, grpcurl) đóng kết nối sớm — vô hại, lệnh vẫn chạy đúng | ghi chú dưới khối Terminal 1: chỉ chạy lại khi port-forward đã thoát | hướng dẫn (thiếu giải thích) |
| vòng kiểm 2 | Terminal 1 | README ngụ ý lệnh `kagent` cần port-forward ở Terminal 1 | CLI tự mở `kubectl port-forward` tạm khi cổng 8083 trống (docs `get-started/your-first-agent`; thấy khi chạy CLI lúc không có port-forward) | sửa lời giải thích: port-forward cố định để nhanh và để số đo không lẫn thời gian mở port-forward; ghi rõ Terminal 1 **bắt buộc** cho grpcurl | hướng dẫn (giải thích) |
| vòng kiểm 3 (30/11) | — | không gặp lỗi (exit khác 0 chỉ ở B và C — README đã báo trước) | | | |
| vòng kiểm 4 (30/11) | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Share chỉ đọc được thực thi ở server (gửi tin bị từ chối); `ttl`, thu hồi, giới hạn `shareMaxTtl` đều đúng như docs
- Hết hạn nhàn rỗi chạy đúng giờ (sai số ≤ một chu kỳ quét); xoá Session kéo theo share
- gRPC API đầy đủ hơn CLI, có reflection để dùng grpcurl ngay

**Nhược điểm / giới hạn**

- CLI thiếu lệnh đổi tên, chia sẻ, thu hồi — phải dùng gRPC
- Ở `insecure`: ai cũng tự khai là chủ Session để đọc, và `allCreators` cho người khác liệt kê mọi Session — không phải ranh giới bảo mật
- `shareMaxTtl` mặc định `0s` → share không hết hạn nếu client quên `ttl`

**Tradeoff**

- Hết hạn nhàn rỗi giải phóng DB và revision ↔ người dùng quay lại sau `idleTtl` mất hội thoại (lịch sử A2A vẫn nằm trong Postgres)

**Nên dùng khi / Không nên dùng khi**

- Nên: chia sẻ cuộc hội thoại chỉ để xem (review, hỗ trợ), có `ttl` ngắn
- Không nên: dựa vào creator ownership để tách người dùng khi auth vẫn `insecure`

**Điểm** (✅ có evidence)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | 2 | 4 | — | 3 | 3 | — | — | — |

- T1 = 4: 8/8 nhận định khớp docs (lệch nhỏ ở cách báo share của Session đã xoá)
- T2 = 2: cơ chế share đúng, nhưng mặc định `insecure` + authorizer cho phép mọi thứ + share không hết hạn
- T3 = 4: lỗi gRPC rõ (`share ttl must not exceed 5m0s`, `invalid or expired share token`)
- T5 = 3: đủ vòng đời Session, nhưng thiếu trên CLI
- T6 = 3: phải dùng grpcurl cho thao tác thường ngày (đổi tên, chia sẻ)

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Tạo Session | bước A | 5 | 103 ms · 85 ms · 92 ms · 87 ms · 87 ms | Talos homelab |
| Session nhàn rỗi bị xoá (idleTtl 120 s, quét 15 s) | bước C | 5 | 131 s · 136 s · 121 s · 131 s · 131 s (đo bằng vòng hỏi 5 s) | |

## Rút ra

- Cập nhật ma trận (SE-01, SE-02, SE-03, IF-06, SC-03), `docs/10-bao-mat.md` (share, insecure), UC04/UC05

## Câu hỏi mở

-

## Dọn dẹp

```bash
kubectl -n kagent delete -f $M/01-agent.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Nếu chưa chạy lại setup ở cuối bước C: source .env && ./scripts/kagent-setup.sh
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
