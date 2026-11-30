# Lab 27 — Context compaction

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (2 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Cấu hình hai chiến lược compaction trên Harness: sliding window (`compactionInterval`, `overlapSize`) và tail retention (`tokenThreshold`, `eventRetentionSize`); dùng summarizer model riêng
- Đo `inputTokens` mỗi lượt của cùng một hội thoại dài trên 3 Agent (không nén / cửa sổ / đuôi) — cùng AgentTemplate
- Xem chi tiết đầu hội thoại có sống sót qua tóm tắt không
- Luật admission (CEL), summarizer thiếu ModelConfig, đổi summarizer → revision mới

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-13` · Use case: UC04

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Cấu hình sai bị API server từ chối lúc admission: thiếu chiến lược; `tokenThreshold` thiếu `eventRetentionSize`; `overlapSize` thiếu `compactionInterval`; `promptTemplate` thiếu `{conversation_history}` | `agents/context-management#admission-rules` | A | ✅ cả 4 bị từ chối lúc admission |
| 2 | Compaction cấu hình trên Harness: cùng AgentTemplate nén khác nhau trên hai Harness | `agents/context-management` | B, C | ✅ một AgentTemplate, 3 Agent, 3 revision khác nhau |
| 3 | Không nén: `inputTokens` tăng đều theo số lượt | — (đối chứng) | C | ✅ +816 token mỗi lượt (1 245 → 8 591) |
| 4 | Sliding window: cứ `compactionInterval` lượt thì tóm tắt → `inputTokens` giảm theo chu kỳ | `#configure-compaction` | C | ✅ kéo xuống ở lượt 4, 6, 9 (chu kỳ 3 ± 1 vì `overlapSize: 1`) |
| 5 | Tail retention: vượt `tokenThreshold` thì tóm tắt, giữ `eventRetentionSize` event cuối → `inputTokens` bị chặn trên | `#configure-compaction` | C | ✅ vượt ngưỡng 3 000 thì đứng quanh 3 780 |
| 6 | Summarizer riêng được dùng (thấy model `gemini-3.1-flash-lite` trong usage); không đặt thì dùng model của agent | `#summarizer-model-and-revisions` | C | ❓ cột usage theo model **trống** ở mọi lượt — không thấy token của summarizer trong usage của task, nên không xác nhận được model nào tóm tắt |
| 7 | Summarizer trỏ ModelConfig không tồn tại → `ResolvedRefs=False`, `resolve summarizer ModelConfig …: not found` | `#verify-the-configuration` | D | ✅ `resolve summarizer ModelConfig "lab27-khong-co": resolve ModelConfig "kagent/lab27-khong-co": not found` |
| 8 | Đổi summarizer → revision mới cho mọi Agent trên Harness, kể cả khi chọn đúng model của agent (no-op về ngữ nghĩa) | `#summarizer-model-and-revisions` | E | ❌ đổi summarizer "mặc định" sang trỏ thẳng `default-model-config` → revision **giữ nguyên**: digest tính trên cấu hình đã phân giải |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/context-management`
- `examples/a2a-agents#read-token-usage`, `reference/a2a-metadata#token-usage` — usage nằm ở `task.metadata["https://kagent.dev/extensions/usage/v1"]`, tính cho **mọi** lần gọi model trong task (kể cả lần gọi summarizer nếu nó chạy trong task)

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Summarizer dùng `gemini-3.1-flash-lite`. Lúc soạn: model này trả lời được nhưng lần gọi đầu bị `503 high demand`; runtime không tự retry, nên nếu bước C có lượt lỗi 503 thì chạy lại bước đó.
- Chi phí: bước C gửi khoảng 3 × 11 lượt, mỗi lượt kèm ~750 token đệm — tổng cỡ 100k token input trên flash-lite.
- Lab này **không** đụng `kagent-default` (chỉ dùng nó làm đối chứng); compaction bật trên 2 Harness riêng.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/27-context-compaction/manifests
  B=.runs/lab27; mkdir -p $B
  USAGE=https://kagent.dev/extensions/usage/v1
  FILL=$(for i in $(seq 1 40); do printf 'Line %d: the quick brown fox jumps over the lazy dog near the old river bank. ' $i; done)
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  rev() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='desired={.status.desiredRevision} latest={.status.latestSuccessfulRevision}{"\n"}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # chay <agent> <so luot>: một Session, lượt 1 giao một mã cần nhớ, các lượt sau kèm ~750 token đệm;
  # in inputTokens mỗi lượt (tổng và theo model), cuối cùng hỏi lại mã. SID lưu ở $B/<agent>.sid
  chay() { local sid i m k out
    sid=$(moi "$1"); echo "$sid" >| $B/$1.sid; printf 'luot\tinputTokens\ttheo model\ttrang thai\n'
    for i in $(seq 1 "$2"); do
      if [ "$i" = 1 ]; then m="Remember this code: BLUE-HERON-42. Reply with just: OK 1"; else m="Turn $i. Filler text, do not summarize it: $FILL Reply with just: OK $i"; fi
      for k in 1 2 3 4; do      # lượt lỗi vì 429/503 (quota free tier, Google quá tải): chờ 60 s rồi gửi lại
        out=$(kagent agent invoke --session "$sid" --task "$m" -o json 2>&1)
        printf '%s' "$out" | grep -q -E 'Error (429|503)' || break; echo "(luot $i: Gemini 429/503 - cho 60 s roi gui lai)" >&2; sleep 60
      done
      printf '%s' "$out" | jq -r --arg u "$USAGE" --arg i "$i" '"\($i)\t\(.task.metadata[$u].inputTokens // "-")\t\(.task.metadata[$u].models // [] | map(.model + "=" + (.inputTokens | tostring)) | join(","))\t\(.task.status.state)"' 2>/dev/null || printf '%s\t-\t\t%s\n' "$i" "$(printf '%s' "$out" | head -1 | cut -c1-80)"
    done
    noi "$sid" "What code did I ask you to remember at the start? Answer with just the code."; }
  ```
  Hàm `chay` đã chạy thử trong zsh và bash với CLI giả: định dạng bảng và cách đọc usage đúng như trên.

## Các bước

Chạy **theo thứ tự**: C cần agent của B; D, E độc lập với C.

### A — Luật admission

```bash
kubectl apply --dry-run=server -f $M/03-api-tu-choi.yaml
```

Mong đợi (nhận định 1): cả 4 bị từ chối — `at least one of the fields in [compactionInterval tokenThreshold] must be set`, `tokenThreshold and eventRetentionSize must be specified together`, `overlapSize requires compactionInterval`, `promptTemplate must contain {conversation_history}`.

### B — Hai Harness có compaction, ba Agent cùng một template

```bash
kubectl apply -f $M/01-harness.yaml -f $M/02-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab27-goc agents.api.kagent.dev/lab27-cua-so agents.api.kagent.dev/lab27-duoi --timeout=300s
for a in lab27-goc lab27-cua-so lab27-duoi; do echo "$a: $(rev $a)"; done
```

Mong đợi (nhận định 2): 3 Agent Ready, cùng AgentTemplate `lab27-tro-ly` nhưng **3 revision khác nhau** (compaction và summarizer nằm trong revision).

### C — Hội thoại dài: đo token mỗi lượt

```bash
chay lab27-goc 10    | tee $B/goc.tsv
chay lab27-cua-so 10 | tee $B/cua-so.tsv
chay lab27-duoi 10   | tee $B/duoi.tsv
paste <(cut -f1,2 $B/goc.tsv) <(cut -f2 $B/cua-so.tsv) <(cut -f2 $B/duoi.tsv) | head -11 | column -t
```

Mong đợi (nhận định 3–6):

- `lab27-goc`: `inputTokens` tăng đều, mỗi lượt thêm khoảng 750–850 (đo được 816 với `gemini-3.1-flash-lite`; lượt 10 cỡ 8.500)
- `lab27-cua-so`: giảm sau các lượt 3, 6, 9 (± 1 vì `overlapSize: 1`); ở các lượt có tóm tắt, cột "theo model" có `gemini-3.1-flash-lite=…` — thực tế (30/11) cột này **trống** ở mọi lượt: token của bước tóm tắt không được tính vào usage của task
- `lab27-duoi`: tăng tới quanh ngưỡng 3.000 rồi bị kéo xuống và đứng quanh 3.800; summarizer là model của chính agent (`default-model-config`) (model của agent) nên không có model thứ hai trong usage
- Câu hỏi cuối: `lab27-goc` trả `BLUE-HERON-42`; ghi lại hai agent có nén còn nhớ mã không (prompt tóm tắt của `lab27-cua-so` dặn giữ nguyên mã; `lab27-duoi` dùng prompt mặc định)

Vẽ biểu đồ từ 3 file `.tsv` cho phần Kết quả nếu muốn.

```bash
for a in lab27-goc lab27-cua-so lab27-duoi; do del $(cat $B/$a.sid); done
```

### D — Summarizer trỏ tới ModelConfig không tồn tại

```bash
kubectl apply -f $M/04-thieu-summarizer.yaml
sleep 15; cond lab27-thieu-mc
```

Mong đợi (nhận định 7): `ResolvedRefs=False`, message `resolve summarizer ModelConfig "lab27-khong-co": resolve ModelConfig "kagent/lab27-khong-co": not found`; `Ready=False`.

### E — Đổi summarizer sang chính model của agent: revision có đổi không

```bash
R=$(kubectl -n kagent get agents.api.kagent.dev lab27-duoi -o jsonpath='{.status.latestSuccessfulRevision}'); echo "cu: $R"
kubectl -n kagent patch harnesses.api.kagent.dev lab27-duoi --type merge -p '{"spec": {"kagent": {"compaction": {"summarizer": {"modelConfigRef": {"name": "default-model-config"}}}}}}'
sleep 15; rev lab27-duoi; rev lab27-goc
```

Mong đợi (nhận định 8): `lab27-duoi` **giữ nguyên** revision — summarizer "mặc định" vốn đã là model của agent (`default-model-config`), nên cấu hình đã phân giải không đổi và digest không đổi (README cũ đoán có revision mới; đo 30/11: không). `lab27-goc` cũng giữ nguyên.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py), model `gemini-3.1-flash-lite` — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log).

`inputTokens` mỗi lượt (vòng 2):

| Lượt | không nén (`lab27-goc`) | cửa sổ 3 lượt (`lab27-cua-so`) | đuôi, ngưỡng 3 000 (`lab27-duoi`) |
|---:|---:|---:|---:|
| 1 | 1 245 | 1 246 | 1 245 |
| 3 | 2 877 | 4 065 | 2 877 |
| 4 | 3 693 | **2 910** | 3 786 |
| 6 | 5 325 | **2 155** | 3 775 |
| 9 | 7 773 | **2 226** | 3 781 |
| 10 | 8 591 | 3 044 | 3 783 |

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | 4 lỗi admission | ✅ |
| B | 3 Agent Ready, 3 revision khác nhau | ✅ |
| C | bảng trên; cả 3 vẫn nhớ `BLUE-HERON-42`; cột usage theo model trống | ✅ |
| D | `ResolvedRefs=False` đúng thông báo | ✅ |
| E | revision `lab27-duoi` giữ nguyên `0c2f…` | ✅ (Mong đợi đã sửa) |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | C | lượt 9 của `lab27-cua-so` `FAILED` vì 429 | quota 15 request/phút; `chay` không tự gửi lại | `chay` gửi lại lượt lỗi 429/503 sau 60 s | hướng dẫn |
| vòng 1 | C | +816 token/lượt, README ghi 750–800; summarizer ghi là `gemini-3.5-flash-lite` | đo với `gemini-3.1-flash-lite` (đổi model 30/11) | ghi khoảng 750–850; summarizer = model của agent | hướng dẫn (mong đợi) |
| vòng 1 | E | revision không đổi, README đoán có revision mới | digest tính trên cấu hình đã phân giải | sửa Mong đợi, nhận định 8 ❌ | hướng dẫn (mong đợi) |
| vòng 2 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Hai chiến lược chạy đúng: cửa sổ kéo token về ~2–3 nghìn theo chu kỳ, đuôi giữ trần ~3,8 nghìn; agent vẫn nhớ thông tin đầu hội thoại
- Cấu hình ở Harness, admission chặn cấu hình sai; revision không đổi khi cấu hình phân giải không đổi

**Nhược điểm / giới hạn**

- Không thấy token của summarizer trong usage của task → khó tính chi phí thật
- Chỉ harness `kagent`; mỗi đổi cấu hình = revision mới cho mọi Agent trên Harness (nếu cấu hình phân giải đổi)

**Tradeoff**

- Ít token hơn cho hội thoại dài ↔ mất chi tiết đầu hội thoại nếu bản tóm tắt bỏ sót; thêm lần gọi summarizer
- Cấu hình theo Harness: mọi agent trên Harness nén giống nhau; muốn khác phải tách Harness

**Nên dùng khi / Không nên dùng khi**

- Nên: hội thoại dài (SRE nhiều lượt, UC01) — chọn "đuôi" để có trần token ổn định
- Không nên: khi cần tính chính xác chi phí token (summarizer không hiện trong usage)

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 4 | — | 3 | 4 | 4 | 4 | 2 | — | — |

- T1 = 4: 6/8 nhận định khớp; 1 không xác nhận được (usage summarizer), 1 do README đoán sai
- T3 = 3: admission chặn sớm; summarizer thiếu ModelConfig báo rõ
- T4 = 4: lượt 10 còn 35–44 % token so với không nén
- T5 = 4: hai chiến lược, summarizer riêng
- T6 = 4: khai báo vài dòng trong Harness
- T7 = 2: không thấy token tóm tắt trong usage

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| `inputTokens` lượt 10: không nén / cửa sổ / đuôi | bước C | 2 hội thoại × 3 | 8 591 / 4 612 · 3 044 / 3 764 · 3 783 | `gemini-3.1-flash-lite` |
| Tổng `inputTokens` 10 lượt mỗi agent | cộng cột 2 ở bước C (vòng 2) | 1 | 49 172 / 32 630 / 32 644 (−34 %) | |

## Rút ra

- Cập nhật ma trận (TL-13), UC04 (hội thoại dài), `danh-gia/ket-luan.md` nếu tóm tắt làm mất thông tin

## Câu hỏi mở

- Summarizer bị 503 thì lượt đó lỗi hay bỏ qua bước tóm tắt?

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/04-thieu-summarizer.yaml -f $M/02-agents.yaml -f $M/01-harness.yaml --ignore-not-found
rm -rf $B
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
