# Lab 32 — Bring your own agent (BYO)

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (1 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `byo` · Model: — (agent không gọi model)

## Mục tiêu

- Chạy ví dụ BYO "mờ" của kagent (`go/core/test/byoa2a`, luôn trả một chuỗi cố định)
- Chạy agent BYO tự viết ([`src/lab32/main.go`](src/lab32/main.go)): in lại những gì nó nhận từ AgentTemplate, đếm lượt trong RAM và trên `/data` — để phân xử chỗ docs tự mâu thuẫn về snapshot
- Đổi AgentTemplate mà không build lại image; thử lỗi "sai cổng mà vẫn READY"; các luật API/biên dịch của Harness `byo`

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-11`, `IF-05` · Use case: UC06

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Harness `byo` bắt buộc `workload.command`, `workload.image` pin digest | `agents/bring-your-own-agent#the-a2a-contract` | A | ✅ thiếu command / image, image không pin digest đều bị API từ chối |
| 2 | Helper Go lấy bootstrap bundle từ kagent lúc khởi động — chạy ngoài Substrate thì không lên | `#compare-byo-and-declarative-agents` | B | ✅ chạy image ngoài Substrate: `decode bootstrap descriptor: unexpected end of JSON input` |
| 3 | `modelConfig` tuỳ chọn với `byo`; Agent mờ chỉ cần `description` | `examples/a2a-byo` | C | ✅ Agent mờ đủ condition `True`, không cần `modelConfig` |
| 4 | Agent card của Agent `byo` không khai báo extension nào (kể cả HITL) | `#compare-byo-and-declarative-agents` | C | ✅ card: `extensions: null` |
| 5 | Agent "có cấu hình" đọc được prompt, model, tool của AgentTemplate từ `/config/config.json` | `#compare-byo-and-declarative-agents` | D | ✅ đọc được `description`, `instruction`, `model`, số HTTP tool; nhưng `name` **rỗng** |
| 6 | **Docs tự mâu thuẫn trong cùng trang**: "snapshots the whole Actor … state in memory keeps it across a suspend" và "A suspend keeps only the durable volume mounted at `/data`" | `#responsibilities-on-each-side-of-the-a2a-boundary` | D | ✅ phân xử: `luot_ram` luôn `1`, `luot_data` tăng 1→2→3 → snapshot chỉ giữ `/data`, **không** giữ bộ nhớ tiến trình |
| 7 | Sửa AgentTemplate → revision mới, Session mới thấy cấu hình mới, không cần build lại image; Session cũ giữ cấu hình cũ | `#compare-byo-and-declarative-agents` | E | ✅ Session cũ giữ instruction cũ, Session mới có instruction mới, không build lại image |
| 8 | Image phục vụ A2A ở cổng khác 80 vẫn `READY` (probe ở 8081), lượt hỏi lỗi `Connect: tunnel failed` | `#the-a2a-contract` (WARNING) | F | ✅ `Ready=True`; lượt hỏi lỗi sau 30 s `input was not accepted; retry after the session becomes available` (câu khác docs, cũng không nhắc cổng) |
| 9 | Harness `byo` từ chối structured output | `#compare-byo-and-declarative-agents` | G | ✅ `Harness runtime "byo" does not support structured output` |
| 10 | Adapter `kagent-langgraph`/`crewai`/`openai` chỉ có JSON-RPC, không đạt contract gRPC | `#known-limitations` | — | 📄 (không thử trong lab này) |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/bring-your-own-agent`, `examples/a2a-byo`
- Mã nguồn agent tự viết: [`src/lab32/main.go`](src/lab32/main.go) — dựa trên `go/core/test/byoa2a/main.go` của kagent v1.0.1

## Chuẩn bị

- kagent đã cài, `FAIL: 0` ở verify. Không cần key model nào.
- `podman`, `git`, `jq`, `uuidgen`. Không cần cài Go: image build trong container `chainguard/go` theo `go/Dockerfile` của kagent.
- Registry: **ttl.sh** như lab 23 (công khai, không cần tài khoản, image tự xoá sau 24 giờ; ai biết tên repo đều kéo được).
- Khi soạn: cả hai image đã build thành công bằng podman trên máy này (~109 MB mỗi image); lần build đầu mất vài phút để tải Go module.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/32-byo-agent/manifests
  B=.runs/lab32; mkdir -p $B
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # day <goi Go> <ten>: build gói trong checkout kagent thành image, đẩy lên ttl.sh, in tham chiếu đã pin digest
  day() { podman build -q --platform linux/amd64 --build-arg BUILDPLATFORM=linux/amd64 --build-arg VERSION=lab32 \
      --build-arg BUILD_PACKAGE="$1" -t "$REPO-$2:24h" -f $B/kagent/go/Dockerfile $B/kagent/go >/dev/null \
    && podman push -q --digestfile "$B/$2.digest" "$REPO-$2:24h" && echo "$REPO-$2@$(cat "$B/$2.digest")"; }
  ```

## Các bước

Chạy **theo thứ tự**: C–G dùng image của B; 03 dùng AgentTemplate `lab32-mau` của 02.

### A — API chặn Harness `byo` sai

```bash
kubectl apply --dry-run=server -f $M/01-api-tu-choi.yaml
```

Mong đợi (nhận định 1): `BYO harnesses must specify workload.command`, `BYO harnesses must specify workload.image`, và `spec.workload.image in body should match '^[^[:space:]@]+@sha256:[a-f0-9]{64}$'`.

### B — Build và đẩy hai image

```bash
rm -rf $B/kagent && git clone -q --depth 1 --branch v1.0.1 https://github.com/kagent-dev/kagent.git $B/kagent
mkdir -p $B/kagent/go/core/test/lab32 && cp labs/32-byo-agent/src/lab32/main.go $B/kagent/go/core/test/lab32/
export REPO=ttl.sh/kagent-lab32-$(uuidgen | cut -c1-8)
export BYO_IMAGE=$(day core/test/byoa2a/main.go byoa2a) LAB32_IMAGE=$(day core/test/lab32/main.go lab32)
printf 'export REPO=%s BYO_IMAGE=%s LAB32_IMAGE=%s\n' "$REPO" "$BYO_IMAGE" "$LAB32_IMAGE" >| $B/env; cat $B/env | tr ' ' '\n'
podman run --rm --entrypoint /app "$REPO-lab32:24h" 2>&1 | head -2
```

Mong đợi (nhận định 2): hai tham chiếu `ttl.sh/kagent-lab32-xxxxxxxx-<ten>@sha256:…`; chạy thẳng image báo `decode bootstrap descriptor: unexpected end of JSON input`. Mở terminal mới thì chạy lại khối helper và `source $B/env`.

### C — Agent BYO mờ

```bash
envsubst '$BYO_IMAGE' < $M/02-byoa2a.yaml | kubectl apply -f -
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab32-mau --timeout=300s
cond lab32-mau
curl -s http://localhost:8083/agents/kagent/lab32-mau/.well-known/agent-card.json | jq -c '{name, extensions: .capabilities.extensions}'
S=$(moi lab32-mau); noi $S "hello"; noi $S "hello again"; del $S
```

Mong đợi (nhận định 3, 4): Agent đủ condition `True` dù template không có `modelConfig`; card **không** có `extensions` (Agent khai báo ở các lab trước có `hitl/v1`, `usage/v1`); cả hai lượt trả `BYO agent response`.

### D — Agent BYO tự viết: cấu hình nhận được, RAM hay `/data`

```bash
envsubst '$LAB32_IMAGE' < $M/03-lab32.yaml | kubectl apply -f -
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab32-rieng --timeout=300s
S1=$(moi lab32-rieng); echo "S1=$S1"
noi $S1 "xin chao"
noi $S1 "lan hai"
noi $S1 "lan ba"
```

Mong đợi (nhận định 5, 6):

- `LAB32: XIN CHAO | luot_data=1 luot_ram=1 | name="" | description="Agent BYO tu viet cua lab 32." | instruction="Ban la agent BYO cua lab 32." | model=gemini-3.1-flash-lite | http_tools=1` (`name` **rỗng** — cấu hình biên dịch không có tên agent; `model` là model của `default-model-config`)
- Lượt 2, 3: `luot_data` tăng `2`, `3`. Ghi lại `luot_ram`: **luôn `1`** → snapshot chỉ giữ `/data` (đúng với `suspend-and-resume`, câu "snapshots the whole Actor" sai); tăng theo → câu kia sai

Giữ `S1` cho bước E.

### E — Đổi AgentTemplate, không build lại image

```bash
kubectl -n kagent patch agenttemplates.api.kagent.dev lab32-rieng --type merge -p '{"spec": {"systemPrompt": "Prompt moi, khong build lai image."}}'
sleep 15; kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab32-rieng --timeout=300s
noi $S1 "session cu"
S2=$(moi lab32-rieng); noi $S2 "session moi"
del $S1; del $S2
```

Mong đợi (nhận định 7): Session cũ vẫn in `instruction="Ban la agent BYO cua lab 32."`; Session mới in `instruction="Prompt moi, khong build lai image."`.

### F — Sai cổng mà vẫn READY

```bash
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab32-sai-cong --timeout=300s; cond lab32-sai-cong | grep '^Ready='
ask lab32-sai-cong "hello"
```

Mong đợi (nhận định 8): `Ready=True` (probe `/readyz` ở 8081 vẫn trả lời); sau khoảng 30 s lượt hỏi lỗi `Error: invoke Session: input was not accepted; retry after the session becomes available` — không nhắc tới cổng.

### G — Structured output trên `byo`

```bash
cond lab32-schema | grep -E '^(Compatible|Ready)='
```

Mong đợi (nhận định 9): `Compatible=False [UnsupportedConfiguration] Harness runtime "byo" does not support structured output`.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) — [evidence](evidence/2026-11-30-vong1.log). Hai image (build từ mã nguồn công khai kagent v1.0.1 + `src/lab32/main.go`) đẩy lên `ttl.sh`, tự xoá sau 24 giờ.

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | 3 lỗi admission | ✅ |
| B | build + đẩy 2 image trong 111 s; chạy ngoài Substrate lỗi bootstrap | ✅ |
| C | Agent mờ Ready, card không có extension | ✅ |
| D | `luot_data` 1→2→3, `luot_ram` luôn 1; đọc được description/instruction/model/tool, `name` rỗng | ✅ (Mong đợi sửa `name`, `model`) |
| E | Session cũ instruction cũ, Session mới instruction mới | ✅ |
| F | sai cổng vẫn Ready; lượt hỏi `input was not accepted…` sau 30 s | ✅ (câu lỗi khác docs) |
| G | `byo` từ chối structured output | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | D | `name=""`, README chờ `name="lab32-rieng"`; `model` khác README | cấu hình biên dịch không mang tên agent; model mặc định đổi sang `gemini-3.1-flash-lite` 30/11 | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 | F | câu lỗi `input was not accepted…`, README ghi `Connect: tunnel failed` | runtime trả lỗi chung khi không tới được agent | sửa Mong đợi | hướng dẫn (mong đợi) |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Mang agent tự viết vào được: cùng sandbox, egress, suspend/resume; đọc được cấu hình của AgentTemplate, đổi prompt không build lại image

**Nhược điểm / giới hạn**

- Phải tự viết server A2A gRPC theo contract (helper Go có sẵn; adapter khác chưa đạt); không HITL, không structured output
- Sai cổng vẫn `Ready`, lỗi lúc chạy không nói nguyên nhân; bộ nhớ tiến trình mất sau mỗi lượt

**Tradeoff**

- Toàn quyền vòng lặp agent (framework, model, tool tự chọn) ↔ tự lo nhiều thứ harness `kagent` có sẵn: HITL, memory, structured output, skills (với Python)
- Lỗi cổng/giao thức chỉ lộ ở lượt hỏi đầu tiên, không lộ ở condition

**Nên dùng khi / Không nên dùng khi**

- Nên: agent Go viết bằng helper của kagent, cần sandbox + egress của nền tảng (UC06)
- Không nên: mang thẳng agent LangGraph/CrewAI (adapter chỉ JSON-RPC)

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 2 | — | 3 | 2 | — | — | 3 |

- T1 = 3: 9/9 nhận định đúng ý, 2 câu chữ khác docs
- T2 = 4: agent tự viết vẫn chạy trong sandbox + egress của nền tảng
- T3 = 2: sai cổng vẫn Ready, lỗi không rõ
- T5 = 3: contract gRPC + helper Go; ngôn ngữ khác phải tự làm
- T6 = 2: phải build/đẩy image, registry phải public
- T9 = 3: dùng chuẩn A2A, nhưng gắn với contract bootstrap của kagent

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Build hai image (có cache module) | bước B | 1 | 111 s (gồm đẩy lên ttl.sh) | podman, Fedora |
| Agent BYO tới `Ready` | bước C, D | 2 | 37,1 s · 34,1 s (gồm kéo image từ ttl.sh) | |

## Rút ra

- Cập nhật ma trận (RT-11, IF-05), `danh-gia/ket-luan.md` (docs mâu thuẫn về snapshot), UC06

## Câu hỏi mở

- Agent BYO tự gọi Gemini: key có được egress gateway chèn như harness `kagent` không (ModelConfig có trong `/config/config.json`)?

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
envsubst '$LAB32_IMAGE' < $M/03-lab32.yaml | kubectl delete -f - --ignore-not-found
envsubst '$BYO_IMAGE' < $M/02-byoa2a.yaml | kubectl delete -f - --ignore-not-found
podman rmi $(podman images --format '{{.Repository}}:{{.Tag}}' | grep kagent-lab32-)
rm -rf $B
# Image trên ttl.sh tự hết hạn sau 24 giờ. Đóng port-forward ở terminal 1 (Ctrl-C)
```
