# Lab 25 — Structured output

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (1 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Đặt `outputSchema` inline và qua ConfigMap (`outputSchemaFrom`); đọc câu trả lời dạng `DataPart`
- Các schema bị từ chối: ở API, ở controller, và các luật riêng cho model `gemini-*`
- Đổi schema trong ConfigMap: revision mới, Session cũ giữ schema cũ, schema hỏng không chặn Session mới
- Câu trả lời sai schema: task lỗi — và với Gemini, câu trả lời sai vẫn lộ ra qua tool call
- Agent có schema chuyển lượt cho subagent

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-11` · Use case: UC02

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Câu trả lời là một `DataPart` `application/json`, metadata có `kagent.dev/a2a/output-schema-sha256`; agent card đổi output mặc định thành `application/json` | `agents/structured-output#read-the-answer` | A | ✅ `mediaType` `application/json`, sha `59a63417…`; agent card `defaultOutputModes` = `application/json` |
| 2 | Digest tính sau khi chuẩn hoá: cùng schema, khác định dạng (YAML inline vs JSON trong ConfigMap) → cùng digest | `#read-the-answer` | B | ✅ sha của schema inline (YAML) và ConfigMap (JSON thụt dòng) **trùng** |
| 3 | API chặn: đặt cả `outputSchema` lẫn `outputSchemaFrom`; `outputSchemaStrict` không có schema | `agents/structured-output` | C | ✅ cả 2 bị chặn với đúng câu |
| 4 | Ngoài portable profile (`oneOf`, `minimum`, gốc không phải object) → `Compatible=False [UnsupportedConfiguration]` | `#supported-schemas`, `#troubleshooting` | D | ✅ `oneOf`, `minimum` → `does not match the portable output profile`; gốc mảng → `const: array does not equal object` |
| 5 | Với `gemini-*`: property không có `type` (chỉ `enum`), `anyOf`, array không có `items` → `output schema for Gemini: …` | `#supported-schemas` | D | ✅ enum không type / `anyOf` → `must have exactly one type`; mảng không `items` → `must set items` (thông báo nêu rõ là kiểm của Go ADK `set_model_response`) |
| 6 | Luật strict vẫn được kiểm dù provider Gemini bỏ qua `outputSchemaStrict` | `#strict-mode` | D | ✅ `outputSchemaStrict: the root object must set additionalProperties to false` |
| 7 | Harness khác `kagent` → `Harness runtime "…" does not support structured output` | `#before-you-begin` | D | ✅ `Harness runtime "codex" does not support structured output` |
| 8 | Thiếu key ConfigMap → `ResolvedRefs=False`, `Compatible` = `Blocked` | `#troubleshooting` | D | ✅ `resolve output schema ConfigMap "lab25-schemas": key … not found`, `Compatible` `Blocked` |
| 9 | Đổi ConfigMap → revision mới nhưng `generation` không đổi; Session cũ giữ schema cũ | `#troubleshooting` (WARNING) | E | ✅ `latest` đổi, `gen` giữ `1`; Session cũ không có `unit`, Session mới có |
| 10 | Schema hỏng không chặn Session mới: chúng chạy bằng `latestSuccessfulRevision` (schema tốt trước đó) | `#troubleshooting` (WARNING) | E | ✅ schema hỏng → `Compatible=False`, `latest` vẫn `R2`; Session mới vẫn chạy schema v2 |
| 11 | Câu trả lời sai schema → `TASK_STATE_FAILED`, `output_validation_failed: … does not conform …`, không publish câu trả lời sai | `#answers-that-fail-validation` | F | ✅ `processor failed: output_validation_failed: root agent output does not conform to its schema` |
| 12 | **Ngoại lệ Gemini**: câu trả lời đi qua tool `set_model_response`, được publish trước khi kiểm → câu trả lời sai vẫn tới caller | `#answers-that-fail-validation` | F | ✅ lịch sử Session có `set_model_response` và `TICKET-abc` dù task lỗi |
| 13 | Agent gốc có schema chuyển lượt cho subagent → `root agent produced no result artifact`, text của subagent vẫn tới caller | `#agents-as-tools` | G | ✅ text "Augustus…" + `output_validation_failed: root agent produced no result artifact`; câu tự trả lời → `{"answer":42,…}` |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/structured-output`

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini (`default-model-config` = `gemini-3.5-flash-lite`, nên luật riêng cho `gemini-*` có hiệu lực). Harness `codex-default` có sẵn từ script cài, chỉ dùng để thấy bị từ chối.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/25-structured-output/manifests
  SHA=kagent.dev/a2a/output-schema-sha256
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  rev() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='gen={.metadata.generation} desired={.status.desiredRevision} latest={.status.latestSuccessfulRevision}{"\n"}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # phan <agent> "<cau hoi>": in part cuối của câu trả lời (data, mediaType, digest schema)
  phan() { local sid; sid=$(moi "$1"); kagent agent invoke --session "$sid" --task "$2" -o json | jq -c --arg k "$SHA" '.task.artifacts[-1].parts[-1] | {data, mediaType, sha: .metadata[$k]}'; del "$sid"; }
  # mcp <tool> '<json>': gọi kagent MCP server (đọc lịch sử Session)
  mcp() { curl -s -X POST http://localhost:8083/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
    -d "$(jq -nc --arg n "$1" --argjson a "$2" '{jsonrpc: "2.0", id: 1, method: "tools/call", params: {name: $n, arguments: $a}}')" | sed -n 's/^data: //p' | jq '.result.structuredContent // .result'; }
  # cho_rev <agent> <revision cu>: chờ latestSuccessfulRevision khác revision cũ (tối đa 3 phút)
  cho_rev() { local i; for i in $(seq 90); do [ "$(kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{.status.latestSuccessfulRevision}')" != "$2" ] && { rev "$1"; return 0; }; sleep 2; done; echo "het gio, revision van la $2"; }
  ```

## Các bước

Chạy **theo thứ tự**: E dùng agent của B; F, G độc lập.

### A — Schema inline

```bash
kubectl apply -f $M/01-inline.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab25-so-hoc --timeout=300s
ask lab25-so-hoc "What is 3 plus 5?"
phan lab25-so-hoc "What is 3 plus 5?"
ask lab25-so-hoc "What is 7 divided by 2?"
curl -s http://localhost:8083/agents/kagent/lab25-so-hoc/.well-known/agent-card.json | jq -c '{defaultOutputModes}'
```

Mong đợi (nhận định 1):

- `{"answer":8,"explanation":"…"}`; `phan` ra `"mediaType":"application/json"` và `sha` 64 ký tự hex — ghi lại `sha`
- `7 / 2`: schema ép số nguyên → ghi lại model trả 3, 4, hay task lỗi
- `defaultOutputModes` = `["application/json"]`

### B — Schema trong ConfigMap

```bash
kubectl apply -f $M/02-configmap.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab25-chia-se --timeout=300s
phan lab25-chia-se "What is 3 plus 5?"
```

Mong đợi (nhận định 2): câu trả lời cùng dạng; `sha` **trùng** với bước A (cùng schema, một bên YAML, một bên JSON có thụt dòng).

### C — API chặn

```bash
kubectl apply --dry-run=server -f $M/03-api-tu-choi.yaml
```

Mong đợi (nhận định 3): `at most one of the fields in [outputSchema outputSchemaFrom] may be set` (docs ghi `outputSchema and outputSchemaFrom are mutually exclusive`) và `outputSchemaStrict requires outputSchema or outputSchemaFrom`.

### D — Controller chặn

```bash
kubectl apply -f $M/04-controller-tu-choi.yaml
sleep 20
for a in lab25-oneof lab25-minimum lab25-goc-mang lab25-gemini-enum lab25-gemini-anyof lab25-gemini-items lab25-strict lab25-codex lab25-thieu-key; do
  echo "== $a"; cond $a | grep -E '^(ResolvedRefs|Compatible)='; done
```

Mong đợi (nhận định 4–8): API nhận cả 9; controller:

- `oneof`, `minimum`, `goc-mang`: `Compatible=False [UnsupportedConfiguration] invalid output schema: schema does not match the portable output profile: …`
- `gemini-enum`, `gemini-anyof`, `gemini-items`: `Compatible=False … output schema for Gemini: …` (`anyOf` hợp lệ trong profile, chỉ bị chặn vì model là Gemini)
- `strict`: `Compatible=False … outputSchemaStrict: …`
- `codex`: `Compatible=False … Harness runtime "codex" does not support structured output` (ghi lại nếu lỗi khác che mất, ví dụ ModelConfig Gemini không hợp codex)
- `thieu-key`: `ResolvedRefs=False [ReferenceResolutionFailed] resolve output schema ConfigMap "lab25-schemas": key "khong-co-key-nay" not found`, `Compatible=False [Blocked]`

### E — Đổi schema trong ConfigMap

```bash
S_CU=$(moi lab25-chia-se); echo "S_CU=$S_CU"
R1=$(kubectl -n kagent get agents.api.kagent.dev lab25-chia-se -o jsonpath='{.status.latestSuccessfulRevision}'); rev lab25-chia-se
kubectl apply -f $M/07-configmap-v2.yaml
cho_rev lab25-chia-se $R1
noi $S_CU "What is 3 plus 5 apples?"
ask lab25-chia-se "What is 3 plus 5 apples?"
R2=$(kubectl -n kagent get agents.api.kagent.dev lab25-chia-se -o jsonpath='{.status.latestSuccessfulRevision}')
kubectl apply -f $M/08-configmap-hong.yaml
sleep 20; rev lab25-chia-se; cond lab25-chia-se | grep -E '^(Compatible|Ready)='
ask lab25-chia-se "What is 3 plus 5 apples?"
del $S_CU
```

Mong đợi (nhận định 9, 10):

- Sau v2: `latest` đổi, `gen` **không** đổi; Session cũ trả `{"answer":8,"explanation":…}` (không `unit`), Session mới có `"unit"`
- Sau bản hỏng: `Compatible=False … portable output profile …`, `latest` vẫn là `R2`; Session mới vẫn chạy và vẫn có `"unit"` (schema v2)

### F — Câu trả lời sai schema

```bash
kubectl apply -f $M/05-pattern.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab25-ticket --timeout=300s
S=$(moi lab25-ticket); echo "S=$S"
noi $S "Create a ticket with ID OPS-42 for: disk full on node 3."
noi $S "Create a ticket with ID TICKET-abc for: memory leak in checkout."
mcp get_session '{"session_id":"'$S'"}' | grep -o -E 'set_model_response|TICKET-abc' | sort | uniq -c
del $S
```

Mong đợi (nhận định 11, 12):

- Lượt 1: `{"ticket":"OPS-42","summary":"…"}`
- Lượt 2: `processor failed: output_validation_failed: root agent output does not conform to its schema` và `Session task … ended in TASK_STATE_FAILED` (nếu model tự sửa thành `OPS-…` cho hợp pattern → ghi lại, đổi ID khác và thử lại)
- Lịch sử Session có `set_model_response` và **`TICKET-abc`** — câu trả lời sai vẫn nằm trong lịch sử dù task lỗi

### G — Agent gốc có schema chuyển lượt cho subagent

```bash
kubectl apply -f $M/06-subagent.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab25-goc --timeout=300s
ask lab25-goc "Who was the first emperor of Rome?"
ask lab25-goc "What is 6 times 7?"
```

Mong đợi (nhận định 13): câu 1 — subagent trả lời bằng text (Augustus) nhưng task lỗi `output_validation_failed: root agent produced no result artifact`; câu 2 — agent gốc tự trả `{"answer":42,…}`.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — [evidence](evidence/2026-11-30-vong1.log). Một lượt ở bước F dính 503, `noi` tự hỏi lại.

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | `{"answer":8,…}`, `application/json`, sha `59a63417…`; `7 / 2` → `3` (schema ép số nguyên); `defaultOutputModes` JSON | ✅ |
| B | cùng sha với bước A | ✅ |
| C | 2 lỗi `is invalid` | ✅ |
| D | 9 agent đúng 9 thông báo (profile, Gemini, strict, codex, thiếu key) | ✅ |
| E | v2: `latest` đổi, `gen=1`; Session cũ không `unit`, mới có; bản hỏng: `latest` giữ `R2`, Session mới vẫn có `unit` | ✅ |
| F | lượt 1 đúng schema; lượt 2 `output_validation_failed`; lịch sử có `set_model_response`, `TICKET-abc` | ✅ |
| G | text của subagent + `root agent produced no result artifact`; câu 2 agent gốc trả JSON | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| trước vòng 1 | Chuẩn bị | `ask`, `noi` không tự hỏi lại khi 429/503 | — | thêm chờ 60 s và hỏi lại (chung cho lab 2x/3x) | hướng dẫn |
| vòng 1 | F | một lượt `Error 503 … high demand` | Google quá tải `gemini-3.1-flash-lite` lúc đó | `noi` tự hỏi lại, lượt sau ra đúng kết quả | môi trường |
| vòng 1 | Dọn dẹp | `session list` còn 1 Session của `lab24-ops` | sót từ lab 24 vòng 2 (hết quota, trước khi `gui` biết tự dọn) | đã xoá tay; lab 24 giờ dọn Session của lượt hỏng | môi trường |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Schema kiểm 2 lớp (API + controller) với thông báo cụ thể tới từng node; profile riêng cho Gemini nêu rõ lý do
- Revision theo digest đã chuẩn hoá; schema hỏng không phá agent đang chạy

**Nhược điểm / giới hạn**

- Chỉ harness `kagent`; Gemini thêm ràng buộc (mỗi node một type, mảng phải có `items`)
- Câu trả lời sai schema vẫn nằm trong lịch sử Session; subagent trả text làm agent gốc lỗi

**Tradeoff**

- Không có fallback về text: an toàn cho máy đọc, nhưng mọi lệch schema là task lỗi
- Schema trong ConfigMap dùng chung được, nhưng đổi ConfigMap không đổi `generation` và schema hỏng chỉ lộ qua condition

**Nên dùng khi / Không nên dùng khi**

- Nên: agent trả dữ liệu cho máy đọc (báo cáo định kỳ UC02, phân loại ticket)
- Không nên: kết hợp schema ở agent gốc với subagent trả text

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | — | 4 | — | 4 | 4 | — | — | — |

- T1 = 4: 13/13 nhận định khớp docs
- T3 = 4: lỗi schema chỉ rõ node và luật; schema hỏng không làm agent ngừng
- T5 = 4: JSON Schema portable + ConfigMap dùng chung
- T6 = 4: khai báo đơn giản, sha giúp phân biệt phiên bản schema

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Đổi ConfigMap → revision mới | `cho_rev` ở bước E | 1 | 16,6 s | Talos homelab |
| Một lượt có schema (`ask`, gồm tạo/xoá Session) | bước A | 3 | 4,4 s · 4,4 s · 4,2 s | `gemini-3.1-flash-lite` |

## Rút ra

- Cập nhật ma trận (TL-11), `docs/10-bao-mat.md` nếu nhận định 12 đúng (dữ liệu sai schema vẫn lưu trong lịch sử), UC02

## Câu hỏi mở

- Giới hạn 64 KiB / độ sâu 32 / 1.000 node chưa thử

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/06-subagent.yaml -f $M/05-pattern.yaml -f $M/04-controller-tu-choi.yaml -f $M/02-configmap.yaml -f $M/01-inline.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
