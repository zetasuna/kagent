# Lab 13 — System prompt và AgentTemplate

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- So sánh 3 cách đặt system prompt: inline, ConfigMap (`systemPromptFrom`), Go template (`promptTemplate` + `include`)
- So sánh template `ref` với template `inline` trong Agent
- Kiểm chứng **revision bất biến**: sửa prompt (ở ConfigMap hoặc AgentTemplate) thì Session cũ có đổi không

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `AG-03`, `AG-05`, `AG-06` · Use case: UC01, UC04

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định (theo tài liệu) | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Sửa AgentTemplate không ảnh hưởng Session đã tạo; chỉ Session tạo sau mới dùng revision mới | `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`, `about/core-concepts` | C | 📄 |
| 2 | Prompt trong ConfigMap đổi được mà không sửa AgentTemplate (và cũng không đổi Session cũ) | `agents/system-prompts#store-the-prompt-in-a-configmap` | B | 📄 |
| 3 | Revision là SHA-256 của cấu hình → trả cấu hình về như cũ thì revision quay lại mã cũ | `about/core-concepts` | B | 📄 (suy ra) |
| 4 | Template `inline` không tạo resource Kubernetes riêng | `about/core-concepts` | A | 📄 |
| 5 | Go template có `.AgentTemplateName`, `.AgentTemplateNamespace`, `.Description`, `include "<configmap>/<key>"` | `agents/system-prompts#template-the-prompt` | A | 📄 |
| 6 | Lỗi prompt hiện ở `ResolvedRefs` (`ReferenceResolutionFailed`) với thông báo theo bảng trong docs | `agents/system-prompts#troubleshooting` | D | 📄 |
| 7 | `systemPrompt` và `systemPromptFrom` loại trừ nhau | CRD `AgentTemplate` | E | 📄 |
| 8 | *(câu hỏi từ lab 11)* Dựng một revision mất bao lâu khi không có agent nào dựng song song | — | B, C | ❓ |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `agents/system-prompts`, `about/core-concepts` (Revision), `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`

## Chuẩn bị
- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Cách nhận biết prompt nào đang chạy: mỗi prompt bắt model kết thúc câu trả lời bằng một **dấu**
  (`[INLINE-1]`, `[PHIEN-BAN-1]`…). Gemini thỉnh thoảng bỏ dấu — khi đó hỏi lại, đừng kết luận vội.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/13-prompt-va-template/manifests
  ms() { date +%s%3N; }
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  rev() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{.status.latestSuccessfulRevision}'; }
  # Chờ revision đã dựng xong (latestSuccessfulRevision) khác mã cũ: chorev <agent> <ma-cu>
  chorev() { local t=$(ms); until [ "$(rev "$1")" != "$2" ]; do sleep 1; [ $(( $(ms) - t )) -gt 180000 ] && { echo "het 180 s, revision chua doi"; return 1; }; done; echo "revision moi san sang sau $(( $(ms) - t )) ms: $(rev "$1")"; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
  ```

## Các bước
Chạy **theo thứ tự**: 02 và 03 cần ConfigMap ở 01; B, C dùng agent ở A.

### A — Ba cách đặt prompt và template inline
```bash
kubectl apply -f $M/01-configmap-prompt.yaml
kubectl apply -f $M/02-templates-agents.yaml
t=$(ms); kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab13-inline agents.api.kagent.dev/lab13-cm agents.api.kagent.dev/lab13-tpl agents.api.kagent.dev/lab13-inline-agent --timeout=300s; echo "ca 4 Ready sau $(( $(ms) - t )) ms"
ask lab13-inline       "Xin chao, ban la ai?"
ask lab13-cm           "Xin chao, ban la ai?"
ask lab13-tpl          "What is your name, which Kubernetes namespace do you live in, and what is your job? Answer from your instructions."
ask lab13-inline-agent "Xin chao, ban la ai?"
kubectl -n kagent get agenttemplates.api.kagent.dev
```
Mong đợi:
- 4 agent `condition met` (4 agent được dựng **song song**, nên thời gian chung ≈ agent chậm nhất)
- `lab13-inline` kết thúc bằng `[INLINE-1]`; `lab13-cm` bằng `[PHIEN-BAN-1]`; `lab13-inline-agent` bằng `[AGENT-INLINE]`
- `lab13-tpl` trả lời tên `lab13-tpl-prompt`, namespace `kagent`, công việc lấy từ `description`, trong tối đa 2 câu (nhờ `include`) (nhận định 5)
- Danh sách AgentTemplate có `lab13-inline-prompt`, `lab13-cm-prompt`, `lab13-tpl-prompt` — **không có** template nào cho `lab13-inline-agent` (nhận định 4)

### B — Sửa prompt ở ConfigMap: Session cũ và Session mới
```bash
R1=$(rev lab13-cm); echo "R1=$R1"
SID1=$(kagent agent session create --agent lab13-cm -o json | jq -r '.session.id')
kagent agent invoke --session "$SID1" --task "Say hi"
# Đổi dấu trong ConfigMap thành [PHIEN-BAN-2] (không đụng AgentTemplate)
kubectl -n kagent patch configmap lab13-prompts --type merge -p '{"data":{"tro-ly":"You are a helpful assistant. Always answer in Vietnamese.\nEnd every answer with the exact marker [PHIEN-BAN-2] on its own line."}}'
chorev lab13-cm "$R1"
kagent agent invoke --session "$SID1" --task "Say hi again"
SID2=$(kagent agent session create --agent lab13-cm -o json | jq -r '.session.id')
kagent agent invoke --session "$SID2" --task "Say hi"
# Trả ConfigMap về như cũ: revision có quay lại R1 không?
R2=$(rev lab13-cm)
kubectl apply -f $M/01-configmap-prompt.yaml
chorev lab13-cm "$R2"; echo "R1=$R1"
del "$SID1"; del "$SID2"
```
Mong đợi (nhận định 2, 3, 8):
- Lượt đầu ở `SID1`: `[PHIEN-BAN-1]`
- `chorev`: revision mới (mã khác `R1`) sẵn sàng sau vài giây — **đây là số đo cho nhận định 8** (một revision dựng riêng)
- Lượt thứ hai ở `SID1` (Session cũ): **vẫn `[PHIEN-BAN-1]`**; `SID2` (Session mới): `[PHIEN-BAN-2]`
- Sau khi trả ConfigMap về: revision mới in ra **trùng `R1`** nếu nhận định 3 đúng; ghi lại thời gian (nhanh hơn lần đầu thì có thể ActorTemplate cũ còn được giữ vì `SID1` đang ghim nó)
- Nếu `chorev` báo hết 180 s: controller không tạo revision mới khi ConfigMap đổi → ghi lại, đó là phát hiện

### C — Sửa AgentTemplate trực tiếp
```bash
R1=$(rev lab13-inline); echo "R1=$R1"
SID3=$(kagent agent session create --agent lab13-inline -o json | jq -r '.session.id')
kagent agent invoke --session "$SID3" --task "Say hi"
kubectl -n kagent patch agenttemplates.api.kagent.dev lab13-inline-prompt --type merge -p '{"spec":{"systemPrompt":"You are a helpful assistant. Always answer in Vietnamese.\nEnd every answer with the exact marker [INLINE-2] on its own line."}}'
kubectl -n kagent get agents.api.kagent.dev lab13-inline -o jsonpath='desired={.status.desiredRevision}{"\n"}latest={.status.latestSuccessfulRevision}{"\n"}'
chorev lab13-inline "$R1"
kagent agent invoke --session "$SID3" --task "Say hi again"
ask lab13-inline "Say hi"
del "$SID3"
```
Mong đợi (nhận định 1, 8):
- Ngay sau `patch`: `desired` khác `latest` (revision mới đang dựng) — nếu đã bằng nhau thì là vì dựng quá nhanh
- `SID3` (Session cũ) vẫn `[INLINE-1]`; Session mới qua `ask`: `[INLINE-2]`

### D — Lỗi prompt hiện ở đâu
```bash
kubectl apply -f $M/03-loi-prompt.yaml
sleep 20
for a in lab13-loi-thieu-key lab13-loi-thieu-cm lab13-loi-include lab13-loi-cu-phap; do echo "== $a"; cond $a | grep -v '=True'; done
```
Mong đợi (nhận định 6) — cả 4 đều `ResolvedRefs=False [ReferenceResolutionFailed]`, `Compatible`/`Ready` = `Blocked`, thông báo:
- `lab13-loi-thieu-key`: `resolve systemPromptFrom: ConfigMap "lab13-prompts" does not contain key "khong-co-key"`
- `lab13-loi-thieu-cm`: `resolve systemPromptFrom: ConfigMap "configmap-khong-ton-tai" not found`
- `lab13-loi-include`: `prompt template "lab13-prompts/khong-co" not found, available: [...]` (liệt kê các key có thật)
- `lab13-loi-cu-phap`: `parse system message template: …`

### E — Hai nguồn prompt cùng lúc (không tạo gì)
```bash
kubectl apply --dry-run=server -f $M/04-sai-cu-phap.yaml
```
Mong đợi (nhận định 7): `at most one of the fields in [systemPrompt systemPromptFrom] may be set`.

## Kết quả
*(điền sau khi chạy — dán output vào `evidence/`)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |
| D | | |
| E | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
- Revision bất biến: Session ổn định ↔ muốn sửa prompt cho cuộc hội thoại đang chạy thì phải tạo Session mới

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| 4 agent dựng song song → Ready | bước A | | | |
| Dựng một revision riêng (sửa ConfigMap) | bước B, `chorev` | | | |
| Trả cấu hình về như cũ | bước B, `chorev` lần 2 | | | |
| Dựng một revision riêng (sửa AgentTemplate) | bước C, `chorev` | | | |

## Rút ra
- Cập nhật ma trận (AG-03, AG-05, AG-06), `docs/01-khai-niem-cot-loi.md` (Revision), `docs/troubleshooting.md`
- Trả lời câu hỏi mở của lab 11 (Ready 0,16 s)

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f $M/03-loi-prompt.yaml -f $M/02-templates-agents.yaml -f $M/01-configmap-prompt.yaml --ignore-not-found
kubectl -n kagent get agents.api.kagent.dev          # mong đợi: không còn agent lab13-*
kagent agent session list                           # còn Session nào thì: del <ID>
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
