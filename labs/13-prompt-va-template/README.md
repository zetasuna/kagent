# Lab 13 — System prompt và AgentTemplate

> Trạng thái: ✅ xong · Ngày: 2026-11-29 · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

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
| 1 | Sửa AgentTemplate không ảnh hưởng Session đã tạo; chỉ Session tạo sau mới dùng revision mới | `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`, `about/core-concepts` | C | ✅ Session cũ vẫn `[INLINE-1]`, Session mới `[INLINE-2]` |
| 2 | Prompt trong ConfigMap đổi được mà không sửa AgentTemplate (và cũng không đổi Session cũ) | `agents/system-prompts#store-the-prompt-in-a-configmap` | B | ✅ đổi ConfigMap → revision mới sau 13,9 s; Session cũ vẫn `[PHIEN-BAN-1]`, mới `[PHIEN-BAN-2]` |
| 3 | Revision là SHA-256 của cấu hình → trả cấu hình về như cũ thì revision quay lại mã cũ | `about/core-concepts` | B | ✅ trả ConfigMap về như cũ → revision quay về đúng mã `R1` sau 62 ms |
| 4 | Template `inline` không tạo resource Kubernetes riêng | `about/core-concepts` | A | ✅ chỉ có 3 AgentTemplate, không có cái nào cho `lab13-inline-agent` |
| 5 | Go template có `.AgentTemplateName`, `.AgentTemplateNamespace`, `.Description`, `include "<configmap>/<key>"` | `agents/system-prompts#template-the-prompt` | A | ✅ trả lời đúng tên `lab13-tpl-prompt`, namespace `kagent`, `description` |
| 6 | Lỗi prompt hiện ở `ResolvedRefs` (`ReferenceResolutionFailed`) với thông báo theo bảng trong docs | `agents/system-prompts#troubleshooting` | D | ✅ cả 4 `ReferenceResolutionFailed`, message đúng bảng docs (lỗi `include` liệt kê key có thật) |
| 7 | `systemPrompt` và `systemPromptFrom` loại trừ nhau | CRD `AgentTemplate` | E | ✅ `at most one of the fields in [systemPrompt systemPromptFrom] may be set` |
| 8 | *(câu hỏi từ lab 11)* Dựng một revision mất bao lâu khi không có agent nào dựng song song | — | B, C | ✅ một revision dựng riêng: 13,9 s (sửa ConfigMap) và 4,3 s (sửa template); vòng kiểm 1 ngược lại: 4,3 s và 14,9 s → **4–15 s** — 0,16 s ở lab 11 là do dựng song song/đã có snapshot |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/system-prompts`, `about/core-concepts` (Revision), `operations/debug#an-edit-to-an-agenttemplate-has-no-effect`

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Cách nhận biết prompt nào đang chạy: mỗi prompt bắt model kết thúc câu trả lời bằng một **dấu** (`[INLINE-1]`, `[PHIEN-BAN-1]`…). Gemini thỉnh thoảng bỏ dấu — khi đó hỏi lại, đừng kết luận vội.
- **Terminal 1** — port-forward cố định tới controller, để chạy suốt lab. CLI vẫn chạy khi thiếu nó (cổng 8083 trống thì CLI tự mở `kubectl port-forward` tạm cho từng lệnh — `get-started/your-first-agent`), nhưng port-forward cố định giúp mỗi lệnh nhanh hơn và số đo thời gian không lẫn thời gian mở port-forward:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
  Terminal này in nhiều dòng `E… portforward.go… Error copying from remote stream to local connection … broken pipe` — vô hại (CLI/grpcurl đóng kết nối sớm, lệnh vẫn chạy đúng). Chỉ chạy lại khi lệnh port-forward đã **thoát** về dấu nhắc.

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
- `chorev`: revision mới (mã khác `R1`) sẵn sàng sau khoảng 4–20 s — **đây là số đo cho nhận định 8** (một revision dựng riêng)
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

- Ngay sau `patch`: `desired` khác `latest` (revision mới đang dựng) — nếu đã bằng nhau thì là vì dựng quá nhanh; `chorev` báo revision mới sau khoảng 4–20 s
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

Chạy 2026-11-29 trên kagent 1.0.1 / Substrate 1.0.0, lệnh nguyên văn — [evidence](evidence/2026-11-29-chay.txt). Gemini giữ đúng dấu ở mọi câu trả lời (không phải hỏi lại).

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | 4 agent Ready sau 7 386 ms (dựng song song); dấu `[INLINE-1]`, `[PHIEN-BAN-1]`, `[AGENT-INLINE]` đúng; `lab13-tpl` trả lời tên, namespace, công việc từ Go template; chỉ 3 AgentTemplate | ✅ |
| B | `R1` → đổi ConfigMap → revision mới sau **13 877 ms**; Session cũ `[PHIEN-BAN-1]`, Session mới `[PHIEN-BAN-2]`; trả ConfigMap về → revision **trùng `R1`** sau 62 ms | ✅ |
| C | ngay sau `patch`: `desired` ≠ `latest`; revision mới sau **4 307 ms**; Session cũ `[INLINE-1]`, Session mới `[INLINE-2]` | ✅ |
| D | cả 4 `ResolvedRefs=False [ReferenceResolutionFailed]`, `Compatible`/`Ready` `Blocked`; message đúng như docs; lỗi `include` liệt kê `available: [lab13-prompts/dinh-dang lab13-prompts/tro-ly]` | ✅ |
| E | `at most one of the fields in [systemPrompt systemPromptFrom] may be set` | ✅ |

**Vòng kiểm 1 — 2026-11-29**: trình chạy trích **nguyên văn mọi khối lệnh** của README, chạy tuần tự trong `zsh -i` với rc của máy này (noclobber, extendedglob, `cat`=`bat`), port-forward chạy nền — [evidence](evidence/2026-11-29-vong1.log). A–E và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: 4 agent Ready sau 18 056 ms; sửa ConfigMap → revision mới sau 4 327 ms, trả về → trùng `R1` sau 63 ms; sửa AgentTemplate → revision mới sau **14 929 ms** (README ghi "vài giây" → sửa thành 4–15 s); dấu của Session cũ/mới đúng.

**Vòng kiểm 2 — 2026-11-29** (xác nhận, cùng cách chạy; cả chuỗi lab 10 → 14 từ cluster trống) — [evidence](evidence/2026-11-29-vong2.log): A–E và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: 4 agent Ready sau 16 636 ms; sửa ConfigMap → revision mới 5 383 ms, trả về → trùng `R1` sau 64 ms; sửa AgentTemplate → revision mới 14 933 ms (trong khoảng 4–15 s); dấu của Session cũ/mới đúng.

**Vòng kiểm 3 — 2026-11-30** (chuỗi xác nhận lab 10 → 14, chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong3.log): A–E và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: 4 agent Ready 17 683 ms; sửa ConfigMap → revision mới 4 312 ms, trả về → trùng `R1` sau 62 ms; sửa AgentTemplate → revision mới 14 927 ms — lần thứ 3 liền ~14,9 s, sát biên 15 s → nới Mong đợi thành 4–20 s.

**Vòng kiểm 4 — 2026-11-30** (vòng cuối của chuỗi xác nhận 10 → 14, `scripts/lab-check.py`) — [evidence](evidence/2026-11-30-vong4.log): A–E và Dọn dẹp khớp Mong đợi, không phải sửa gì: 4 agent Ready 10 381 ms; sửa ConfigMap → revision mới 3 253 ms, trả về → trùng `R1` sau 61 ms; sửa AgentTemplate → revision mới 2 186 ms; đủ 9 dấu đúng chỗ.

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy, kèm cách đã xử lý. Loại: **hướng dẫn** (README sai/thiếu) · **script** · **sản phẩm** (kagent/docs) · **môi trường** (cluster, shell, provider) · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 29/11 lần đầu | — | không gặp lỗi | | | |
| vòng kiểm 1 | B, C | revision mới sau 14,9 s, README ghi "sau vài giây" | thời gian dựng một revision dao động: 4,3–14,9 s qua 4 lần đo | ghi khoảng đo được "4–15 s" ở B và C | hướng dẫn (mong đợi) |
| vòng kiểm 1 | Terminal 1 | 46 dòng `E… Error copying from remote stream to local connection … broken pipe` | client (CLI, grpcurl) đóng kết nối sớm — vô hại, lệnh vẫn chạy đúng | ghi chú dưới khối Terminal 1: chỉ chạy lại khi port-forward đã thoát | hướng dẫn (thiếu giải thích) |
| vòng kiểm 2 | Terminal 1 | README ngụ ý lệnh `kagent` cần port-forward ở Terminal 1 | CLI tự mở `kubectl port-forward` tạm khi cổng 8083 trống (docs `get-started/your-first-agent`; thấy khi chạy CLI lúc không có port-forward) | sửa lời giải thích: port-forward cố định để nhanh và để số đo không lẫn thời gian mở port-forward | hướng dẫn (giải thích) |
| vòng kiểm 3 (30/11) | C | không lỗi; sửa AgentTemplate 3 lần liền đều ~14,9 s — sát biên "4–15 s" | thời gian dựng dao động 4,3–14,9 s | nới thành "4–20 s" để không lệch vì dao động bình thường | hướng dẫn (mong đợi) |
| vòng kiểm 4 (30/11) | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Revision theo digest nội dung: biết chính xác Session nào chạy cấu hình nào; trả cấu hình về là dùng lại revision cũ ngay
- Prompt trong ConfigMap dùng chung được; Go template + `include` ghép mảnh prompt, lấy được tên/namespace/description
- Lỗi prompt hiện ngay ở condition với message cụ thể (key thiếu, ConfigMap thiếu, key có thật để chọn)

**Nhược điểm / giới hạn**

- Sửa prompt không tới được Session đang chạy — người dùng phải mở Session mới
- Mỗi thay đổi dựng lại golden snapshot (4–15 s) trước khi Session mới dùng được

**Tradeoff**

- Revision bất biến: Session ổn định ↔ muốn sửa prompt cho cuộc hội thoại đang chạy thì phải tạo Session mới

**Nên dùng khi / Không nên dùng khi**

- Nên: prompt quản lý bằng GitOps/ConfigMap, cần tái lập cuộc hội thoại theo đúng cấu hình
- Không nên: kỳ vọng sửa prompt "nóng" cho cuộc hội thoại dài đang diễn ra

**Điểm** (✅ có evidence)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | — | 4 | — | 4 | 4 | — | — | — |

- T1 = 4: 7/7 nhận định khớp docs, hành vi revision nhất quán
- T3 = 4: message lỗi prompt cụ thể, kể cả gợi ý key có thật
- T5 = 4: 3 cách đặt prompt (inline, ConfigMap, Go template) phủ các trường hợp thường gặp
- T6 = 4: dùng được ngay; cần hiểu revision để không bất ngờ khi sửa

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| 4 agent dựng song song → Ready | bước A | 5 | 7 386 ms · 18 056 ms · 16 636 ms · 17 683 ms · 10 381 ms | Talos homelab, gVisor |
| Dựng một revision riêng (sửa ConfigMap) | bước B, `chorev` | 5 | 13 877 ms · 4 327 ms · 5 383 ms · 4 312 ms · 3 253 ms | |
| Trả cấu hình về như cũ | bước B, `chorev` lần 2 | 5 | 62 ms · 63 ms · 64 ms · 62 ms · 61 ms (dùng lại revision `R1`) | |
| Dựng một revision riêng (sửa AgentTemplate) | bước C, `chorev` | 5 | 4 307 ms · 14 929 ms · 14 933 ms · 14 927 ms · 2 186 ms | |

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
