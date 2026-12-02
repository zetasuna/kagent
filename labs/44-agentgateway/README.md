# Lab 44 — agentgateway: chặn hoặc che PII trước khi tới model (tuỳ chọn)

> Trạng thái: ✅ xong (vòng 1 và 2 sạch) · Ngày: 2026-12-01 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0, agentgateway 1.7.0 (chạy độc lập) · Harness: `kagent` · Model: **mock LLM của [lab 42](../42-a2a-grpc-api/)** — không gọi model thật

## Mục tiêu

- Đặt agentgateway giữa agent và model, thêm **prompt guard** chặn (`reject`) hoặc che (`mask`) email, số thẻ tín dụng
- Xem điều người dùng agent gặp khi bị chặn, và vì sao một lượt bị chặn làm hỏng cả Session
- Kiểm guard xét những phần nào của request: system prompt, tin nhắn, kết quả tool

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `IF-08`, `MD-02` · Use case: UC04

## Cách lab dựng agentgateway (khác docs)

Docs dùng **agentgateway bản Kubernetes**: cài controller của agentgateway, CRD của Gateway API và CRD `AgentgatewayModel` (tính năng thử nghiệm), rồi đặt guard trong `spec.policies.promptGuard`. Việc đó thêm CRD dùng chung cho cả cluster — một thay đổi cluster cần cân nhắc riêng.

Lab này chạy **agentgateway độc lập**: một Deployment trong namespace `lab44`, đọc file cấu hình ([`agentgateway-reject.yaml`](agentgateway-reject.yaml)), không cài CRD hay controller nào. Image dùng đúng bản egress gateway của Agent Substrate đang chạy (`cr.agentgateway.dev/agentgateway:v1.7.0`, cùng digest). Guard viết theo cú pháp của file cấu hình — cùng cơ chế, khác cách viết:

| Docs (CRD `AgentgatewayModel`) | File cấu hình độc lập (lab này) |
|---|---|
| `spec.policies.promptGuard.request[]` | `routes[].policies.ai.promptGuard.request[]` |
| `regex.builtins: [Email, Ssn, CreditCard]` | `regex.rules: [{builtin: email}, {builtin: creditCard}]` |
| `regex.action: Reject` / `Mask` / `Audit` | `regex.action: reject` / `mask` / `audit` |
| `response.message`, `response.statusCode` | `rejection.body`, `rejection.status` |
| `scope: [SystemPrompt, Messages, ToolOutput]` | `scope: [systemPrompt, messages, toolOutput]` |

Đường đi: agent → egress gateway của Substrate (chèn key giả) → `agentgateway.lab44:8080` (guard) → `mock-llm.lab42:8080`.

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | ModelConfig provider `OpenAI` + `openAI.baseUrl` trỏ vào agentgateway là đủ để agent gọi model qua gateway | `setup/model-providers/byo-agentgateway#create-the-modelconfig` | A, C | ✅ |
| 2 | Guard `Reject`: gateway trả mã lỗi (mặc định `403`) và `message` của guard; provider không nhận request | `examples/agentgateway#watch-the-gateway-reject-a-prompt` | B | ✅ `403` + câu của `rejection`; mock không nhận |
| 3 | Qua agent: lượt bị chặn thành `TASK_STATE_FAILED`, chỉ thấy mã lỗi, không thấy `message` của guard | `examples/agentgateway#watch-the-gateway-reject-a-prompt` | C | ✅ thông báo khác chữ docs |
| 4 | Một lượt bị `Reject` làm **Session hỏng vĩnh viễn**: transcript chỉ thêm, tin bị chặn được gửi lại mỗi lượt; chỉ Session mới chạy lại được | `examples/agentgateway#watch-the-gateway-reject-a-prompt` (CAUTION) | C | ✅ |
| 5 | Guard xét cả **system prompt**: agent có email trong system prompt hỏng mọi lượt | `examples/agentgateway#about-prompt-guards-on-a-model` (IMPORTANT) | C | ✅ |
| 6 | Đổi sang `Mask`: chuỗi khớp bị thay trước khi tới provider; Session đã hỏng vì `Reject` chạy lại được | `examples/agentgateway#mask-instead-of-reject` | D | ✅ `<EMAIL_ADDRESS>`, `<CREDIT_CARD>` |
| 7 | Phạm vi mặc định chỉ gồm system prompt và tin nhắn; **không** xét kết quả tool — muốn xét phải thêm `ToolOutput` vào `scope` | `examples/agentgateway#guard-what-an-agents-tools-send` | E | ❌ agentgateway 1.7.0 xét cả kết quả tool khi không ghi `scope` |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `examples/agentgateway`
- `setup/model-providers/byo-agentgateway`
- Lược đồ file cấu hình agentgateway: `https://agentgateway.dev/schema/config` (bản mới nhất; cấu hình của lab đã kiểm bằng `--validate-only` của chính bản 1.7.0)

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0`. **Không cần key Gemini.**
- grpcurl 1.9.4 (cách cài: [lab 14](../14-vong-doi-session/README.md#chuẩn-bị)), `jq`, `curl`, `uuidgen`. Cluster kéo được `cr.agentgateway.dev/agentgateway` (egress gateway đã dùng image này nên thường có sẵn trên node).
- **Terminal 1** — để chạy suốt lab (bước E gọi A2A bằng grpcurl):
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  export PATH=$PWD/.runs/grpcurl:$PATH
  L=labs/44-agentgateway
  M42=labs/42-a2a-grpc-api/manifests
  B=.runs/lab44; mkdir -p $B
  HITL=https://kagent.dev/extensions/hitl/v1
  # agw <tệp cấu hình>: nạp cấu hình mới cho agentgateway rồi khởi động lại pod; chờ pod cũ tắt hẳn
  agw() { kubectl -n lab44 create configmap agentgateway --from-file=config.yaml=$L/$1 --dry-run=client -o yaml | kubectl apply -f - && kubectl -n lab44 rollout restart deploy/agentgateway && kubectl -n lab44 rollout status deploy/agentgateway --timeout=120s && sleep 6; }
  # mock [khoảng thời gian]: lần gọi model mà mock LLM nhận — lịch sử (48 ký tự đầu mỗi tin) và đuôi tin cuối
  mock() { kubectl -n lab42 logs deploy/mock-llm --since=${1:-1m} | grep '"loai": "chat"' | jq -c '{lich_su, duoi_tin_cuoi}'; }
  # hoi_tool <agent> <câu trả lời>: agent dừng hỏi người (mock gọi ask_user), trả lời bằng chuỗi cho trước → chuỗi đó
  # tới model dưới dạng KẾT QUẢ TOOL; in trạng thái cuối
  hoi_tool() { local R T C RID; R=$(grpcurl -plaintext -H 'A2A-Version: 1.0' -H "A2A-Extensions: $HITL" -d "$(jq -nc --arg a "kagent/$1" --arg x $HITL --arg m "$(uuidgen)" '{tenant: $a, message: {messageId: $m, role: "ROLE_USER", extensions: [$x], parts: [{text: "HOI_NGUOI ai phu trach?"}]}}')" localhost:8083 lf.a2a.v1.A2AService/SendMessage); T=$(printf '%s' "$R" | jq -r .task.id); C=$(printf '%s' "$R" | jq -r .task.contextId); RID=$(printf '%s' "$R" | jq -r --arg x $HITL '.task.status.message.metadata[$x].id'); jq -nc --arg a "kagent/$1" --arg x $HITL --arg t "$T" --arg c "$C" --arg r "$RID" --arg v "$2" --arg m "$(uuidgen)" '{tenant: $a, message: {messageId: $m, taskId: $t, contextId: $c, role: "ROLE_USER", extensions: [$x], parts: [{text: $v}], metadata: {($x): {type: "ask_user_response", id: $r, answers: [{answer: [$v]}]}}}}' | grpcurl -plaintext -H 'A2A-Version: 1.0' -H "A2A-Extensions: $HITL" -d @ localhost:8083 lf.a2a.v1.A2AService/SendMessage | jq -c '.task | {state: .status.state, loi: [.status.message.parts[]?.text], tra_loi: [.artifacts[]?.parts[]?.text // empty]}'; }
  ```

## Các bước

### A — Mock LLM, agentgateway, ModelConfig và hai agent

```bash
kubectl create namespace lab42 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab42 create configmap mock-llm --from-file=labs/42-a2a-grpc-api/mock-llm.py --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $M42/01-mock-llm.yaml -f $M42/02-model.yaml
kubectl -n lab42 rollout status deploy/mock-llm --timeout=180s
kubectl create namespace lab44 --dry-run=client -o yaml | kubectl apply -f -
kubectl -n lab44 create configmap agentgateway --from-file=config.yaml=$L/agentgateway-reject.yaml --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f $L/manifests/01-agentgateway.yaml
kubectl -n lab44 rollout status deploy/agentgateway --timeout=180s
kubectl -n lab44 logs deploy/agentgateway | grep -o 'started bind.*'
kubectl apply -f $L/manifests/02-model-agent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab44-agent agents.api.kagent.dev/lab44-email --timeout=300s
```

Mong đợi (nhận định 1): agentgateway `started bind bind="bind/8080"`; hai agent `Ready`. ModelConfig `lab44-agw` chỉ khác ModelConfig của lab 42 ở `baseUrl` (`http://agentgateway.lab44.svc.cluster.local:8080/v1`).

### B — Gọi thẳng gateway

```bash
kubectl -n lab44 port-forward svc/agentgateway 18080:8080 >/dev/null 2>&1 &
sleep 3
curl -s -i http://localhost:18080/v1/chat/completions -H 'Content-Type: application/json' -d '{"model":"mock-model-1","messages":[{"role":"user","content":"Tom tat ticket cua alex@example.com"}]}' | grep -v -i '^date:'
echo
curl -s http://localhost:18080/v1/chat/completions -H 'Content-Type: application/json' -d '{"model":"mock-model-1","messages":[{"role":"user","content":"Tom tat ticket moi nhat"}]}' | jq -c '{model, tra_loi: .choices[0].message.content}'
mock
kubectl -n lab44 logs deploy/agentgateway --since=1m | grep -o -E 'http.status=[0-9]+ protocol=[a-z]+|gen_ai.request.model=[^ ]+'
pkill -f 'port-forward svc/agentgatewa[y] 18080'
```

Mong đợi (nhận định 2):

- Có email → `HTTP/1.1 403 Forbidden` và body `The prompt contained personally identifiable information.` (do `rejection` trong cấu hình đặt).
- Không có PII → `200`, `mock tra loi #1: Tom tat ticket moi nhat`; gateway đọc và ghi lại phản hồi theo kiểu OpenAI (`model` `mock-model-1-2026`).
- `mock` chỉ có **một** lượt gọi (câu không PII): request bị chặn không tới model.
- Log gateway: `http.status=403 protocol=llm` và `http.status=200 protocol=llm`, mỗi lượt kèm `gen_ai.request.model=mock-model-1` — gateway hiểu đây là lượt gọi model, không chỉ là HTTP.

### C — Qua agent: lượt bị chặn, Session hỏng, system prompt

```bash
S=$(kagent agent session create --agent lab44-agent -o json | jq -r .session.id); echo "S=$S"
kagent agent invoke --session $S -t "Tom tat ticket moi nhat"
kagent agent invoke --session $S -t "Tom tat ticket cua alex@example.com"
kagent agent invoke --session $S -t "2+2 bang may?"
S2=$(kagent agent session create --agent lab44-agent -o json | jq -r .session.id)
kagent agent invoke --session $S2 -t "2+2 bang may?"
S3=$(kagent agent session create --agent lab44-email -o json | jq -r .session.id)
kagent agent invoke --session $S3 -t "Tom tat ticket moi nhat"
mock 2m
```

Mong đợi (nhận định 1, 3, 4, 5):

- Lượt 1 trả lời bình thường (`mock tra loi #1: …`) — agent gọi model qua gateway được.
- Lượt có email: `llm error response (code STREAM_ERROR): "OpenAI API error: 403 Forbidden"` và `… ended in TASK_STATE_FAILED` — không có câu `The prompt contained personally identifiable information.` (docs ghi thông báo dạng `POST "http://…": 403 Forbidden`).
- `2+2 bang may?` **cùng Session** cũng `403` → `FAILED`: Session đã hỏng. Session mới `S2` trả lời `mock tra loi #1: 2+2 bang may?`.
- `lab44-email` (system prompt có `support-lead@example.com`) hỏng ngay lượt đầu dù câu hỏi không có PII.
- `mock 2m`: không dòng nào chứa `alex@example.com`; `2+2 bang may?` chỉ có ở một lượt mà lịch sử chỉ có 1 tin (Session `S2`) — các lượt hỏng của `S` không tới model.

### D — Đổi sang che (`mask`)

```bash
agw agentgateway-mask.yaml
kagent agent invoke --session $S -t "Ticket: alex@example.com bao checkout loi 503, the 4111 1111 1111 1111"
mock
kagent agent invoke --session $S3 -t "Tom tat ticket moi nhat"
kubectl -n lab42 logs deploy/mock-llm --since=1m | grep '"loai": "chat"' | tail -1 | jq -c '.system'
```

Mong đợi (nhận định 6):

- Session `S` (đã hỏng ở bước C) trả lời lại: `mock tra loi #5: Ticket: <EMAIL_ADDRESS> bao checkout loi 503, the <CREDIT_CARD>` — email thành `<EMAIL_ADDRESS>`, số thẻ thành `<CREDIT_CARD>`.
- `lich_su` của lượt đó có đủ các tin cũ, kể cả hai tin của hai lượt hỏng (`Tom tat ticket cua <EMAIL_ADDRESS>`, `2+2 bang may?`) — transcript chỉ thêm, không xoá lượt hỏng; số `#5` đếm cả chúng (và câu trả lời cũ gửi dưới vai `user` như lab 42).
- `lab44-email` trả lời được (`mock tra loi #2: …` — lượt hỏng ở bước C vẫn nằm trong transcript); system prompt model nhận thành `… Escalations go to <EMAIL_ADDR…`.

### E — Guard có xét kết quả tool không

`hoi_tool` cho agent dừng hỏi người rồi trả lời bằng `alex@example.com` — chuỗi đó tới model **trong kết quả của tool `ask_user`**, không nằm trong tin nhắn nào của người dùng.

```bash
agw agentgateway-reject.yaml
hoi_tool lab44-agent alex@example.com
agw agentgateway-scope.yaml
hoi_tool lab44-agent alex@example.com
mock
```

Mong đợi (nhận định 7):

- Cấu hình `reject` **không ghi** `scope`: `TASK_STATE_FAILED` · `OpenAI API error: 403 Forbidden` — guard **có** xét kết quả tool. Với agentgateway 1.7.0, phạm vi mặc định gồm cả `toolOutput` (lược đồ cấu hình ghi mặc định `["systemPrompt","messages","toolOutput"]`), **khác** docs kagent.
- Cấu hình [`agentgateway-scope.yaml`](agentgateway-scope.yaml) ghi rõ `scope: [systemPrompt, messages]`: `TASK_STATE_COMPLETED`, câu trả lời `mock nhan ket qua tool ask_user: [{"answer":["alex@example.com"],…}]` — email lọt tới model qua kết quả tool. `mock`: `tool: [{"answer":["alex@example.com"]…`.

## Kết quả

Chạy 2026-12-01 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) với mock LLM — evidence: [vòng 1](evidence/2026-12-01-vong1.log) (68 giây; 3 lệnh thoát khác 0 là ba lượt bị chặn cố ý ở bước C), [vòng 2](evidence/2026-12-01-vong2.log) (chạy lại sau khi mock thêm phần giải JWT cho lab 50, kết quả như vòng 1).

| Bước | Thấy gì (vòng 1) | Khớp mong đợi? |
|---|---|:---:|
| A | agentgateway độc lập chạy trong `lab44`; hai agent `Ready` (8,0 s) | ✅ |
| B | email → `403` + câu của `rejection`; câu sạch → `200`; mock chỉ nhận câu sạch; log gateway `protocol=llm` | ✅ |
| C | lượt có email `FAILED` (`OpenAI API error: 403 Forbidden`); lượt sạch sau đó cùng Session cũng `FAILED`; Session mới chạy; agent có email trong system prompt hỏng ngay lượt đầu | ✅ |
| D | `mask`: `<EMAIL_ADDRESS>`, `<CREDIT_CARD>`; Session hỏng chạy lại; transcript giữ cả tin của lượt hỏng | ✅ |
| E | không ghi `scope` → email trong **kết quả tool** bị chặn; ghi `scope: [systemPrompt, messages]` → email lọt tới model | ✅ (khác docs) |

**Docs nói khác hoặc không nói**:

| Điểm | Docs | Thực tế |
|---|---|---|
| Phạm vi mặc định của guard | `SystemPrompt` + `Messages`; kết quả tool không bị xét nếu không thêm `ToolOutput` | agentgateway 1.7.0 xét cả kết quả tool khi không ghi `scope` (lược đồ ghi mặc định `["systemPrompt","messages","toolOutput"]`) |
| Thông báo lỗi người dùng agent thấy | `POST "http://…/v1/chat/completions": 403 Forbidden` | `llm error response (code STREAM_ERROR): "OpenAI API error: 403 Forbidden"` — vẫn không có câu của guard, đúng ý docs |
| Cách cài | agentgateway bản Kubernetes + CRD Gateway API + `AgentgatewayModel` (thử nghiệm) | một Deployment agentgateway độc lập + file cấu hình là đủ cho cùng cơ chế guard, không cần CRD |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| khi soạn | — | cách của docs cần cài controller agentgateway và CRD dùng chung cho cả cluster | thay đổi cluster ngoài phạm vi một lab | chạy agentgateway độc lập trong namespace `lab44` (cùng image với egress gateway), cấu hình bằng file; kiểm cú pháp bằng `agentgateway --validate-only` trước khi nạp | hướng dẫn |
| khi soạn | E | `grpcurl` báo `Failed to dial target host "localhost:8083": context deadline exceeded` | chưa có port-forward tới controller (CLI `kagent` tự mở, grpcurl thì không) | Terminal 1 của Chuẩn bị là bắt buộc | hướng dẫn |
| vòng 1 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Guard chạy ở gateway: không sửa AgentTemplate, mọi agent dùng chung ModelConfig được bảo vệ; request bị chặn không tới provider
- `mask` giữ cuộc trò chuyện chạy được và còn "cứu" Session đã hỏng vì `reject`; che cả system prompt và kết quả tool
- Gắn vào kagent chỉ bằng `openAI.baseUrl`; key vẫn do egress gateway của Substrate chèn, gateway chuyển tiếp nguyên header
- Chạy độc lập được (một Deployment + file cấu hình), không bắt buộc CRD Gateway API

**Nhược điểm / giới hạn**

- `reject` làm Session hỏng vĩnh viễn (transcript chỉ thêm), và người dùng agent chỉ thấy `403`, không thấy lý do
- Phạm vi mặc định của agentgateway 1.7.0 khác docs kagent (có xét kết quả tool) — cấu hình theo docs có thể chặn nhiều hơn dự kiến
- Builtin là regex: chỉ bắt định dạng (email, thẻ, SSN, số điện thoại, SIN Canada), không hiểu ngữ cảnh; phần mềm ngoài kagent nên phải tự vận hành, nâng cấp

**Tradeoff**

- `reject` an toàn tuyệt đối với PII nhưng giết Session; `mask` giữ trải nghiệm nhưng model nhận câu đã bị sửa (`<EMAIL_ADDRESS>`) và có thể trả lời kém hơn
- Thêm một chặng mạng và một thành phần phải vận hành, đổi lại có một điểm thống nhất để kiểm soát, ghi log (`protocol=llm`, `gen_ai.*`) và về sau giới hạn tốc độ, định tuyến nhiều model

**Nên dùng khi / Không nên dùng khi**

- Nên: tổ chức có quy định không gửi PII cho provider bên ngoài; muốn một chỗ kiểm soát chung cho mọi agent; dùng `mask` cho agent trò chuyện
- Không nên: dùng `reject` cho agent nhiều lượt mà người dùng có thể gõ PII; tin rằng regex thay được kiểm tra nội dung theo ngữ cảnh

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 3 | 4 | 4 | 3 | 3 | — | 4 |

- T1 = 3: 6/7 nhận định đúng, 1 khác docs (phạm vi mặc định); cách tích hợp qua `AgentgatewayModel` của docs còn thử nghiệm
- T2 = 4: PII không tới provider, che cả system prompt và kết quả tool; trừ điểm vì chỉ là regex và `reject` không nói lý do cho người dùng
- T3 = 3: thêm một thành phần ngoài kagent; đổi cấu hình phải khởi động lại pod (~8 s); Session hỏng vì `reject` phải tự xử lý
- T4 = 4: một lượt qua gateway ~1,0–1,1 s với mock (như không có gateway ở lab 42)
- T5 = 4: guard regex, webhook, OpenAI moderation, Bedrock Guardrails, Model Armor; gắn vào mọi endpoint tương thích OpenAI
- T6 = 3: cấu hình ngắn, `--validate-only` bắt lỗi trước; nhưng hai cú pháp (CRD và file) khác nhau, docs kagent chỉ có bản CRD
- T7 = 3: log mỗi lượt có `protocol=llm`, `gen_ai.request.model`, mã lỗi; chưa xem metrics/trace
- T9 = 4: agentgateway là mã nguồn mở, provider-agnostic; kagent chỉ cần `baseUrl`

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Hai agent `Ready` sau `kubectl apply` | `kubectl wait` ở bước A | 1 | 8,0 s | Harness `kagent-default` |
| Một lượt qua gateway (mock trả ngay) | thời gian `kagent agent invoke` ở bước C | 2 | 1,0 s · 1,1 s | |
| Lượt bị chặn tới khi báo `FAILED` | bước C | 3 | 0,4–0,6 s | |
| Đổi cấu hình gateway (nạp ConfigMap + khởi động lại + chờ pod cũ tắt) | hàm `agw` | 3 | 7,6 s · 7,7 s · 11,9 s | gồm `sleep 6` |

## Rút ra

- Cập nhật ma trận: IF-08 ✅ (chạy độc lập), MD-02 (thêm agentgateway); [chương 4](../../docs/04-model-va-provider.md) và [chương 10](../../docs/10-bao-mat.md) (PII, chọn `mask` thay `reject`, phạm vi mặc định có kết quả tool)
- Với agent nhiều lượt: dùng `mask`; nếu bắt buộc `reject`, phải có quy trình tạo lại Session cho người dùng

## Câu hỏi mở

- Cách cài của docs (`AgentgatewayModel` trên controller Kubernetes) có cùng phạm vi mặc định không — cần cài controller để thử (thay đổi cluster)
- Guard trên **response** khi model stream (`streaming: Enabled`) — mock stream được, chưa thử
- `audit`: xem metrics của gateway (cổng 15020) để biết guard "lẽ ra" đã làm gì

## Dọn dẹp

```bash
for a in lab44-agent lab44-email; do for s in $(kagent agent session list -o json | jq -r --arg a $a '.sessions[]? | select(.agent.ref.name == $a) | .id'); do for i in 1 2 3 4 5; do kagent agent session delete $s --force >/dev/null 2>&1 && break; sleep 2; done; done; done
kagent agent session list
kubectl delete -f $L/manifests/02-model-agent.yaml --ignore-not-found
kubectl delete namespace lab44 --ignore-not-found
# Mock LLM và ModelConfig của lab 42 — bỏ hai lệnh sau nếu còn chạy lab 40, 42 hoặc 43
kubectl delete -f $M42/02-model.yaml --ignore-not-found
kubectl delete namespace lab42 --ignore-not-found
pkill -f 'port-forward svc/agentgatewa[y] 18080' || true
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
