# Lab 31 — Harness Claude và Codex

> Trạng thái: ✅ xong (không có key Anthropic/OpenAI thật — chỉ kiểm biên dịch và egress) · Ngày: 2026-11-30 (1 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `codex`, `claude` (đối chứng `kagent`) · Model: Gemini `gemini-3.1-flash-lite` (từ 30/11: `gemini-3.5-flash-lite` hết quota ngày của key free tier)

## Mục tiêu

- Chỉ có key Gemini: xác nhận Gemini bị từ chối trên `codex`/`claude`, và kiểm từng ràng buộc mà hai Harness này áp lên AgentTemplate — đều lộ ra lúc biên dịch (condition/warnings), không cần gọi model
- Dùng ModelConfig Anthropic với **key giả** để agent trên `claude` biên dịch được, rồi xem egress chèn key và lỗi lúc chạy

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `RT-09`, `RT-10`, `AG-08`, `MD-03` · Use case: UC03

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | ModelConfig Gemini trên `codex`/`claude` → `Compatible=False`, reason `UnsupportedConfiguration` | `agents/agent-harness#model-provider-support` | B | ✅ `Codex/Claude does not support ModelConfig provider "Gemini"` |
| 2 | `claude` + Anthropic biên dịch được; credential vẫn do egress gateway chèn (key không vào Actor) | `agents/agent-harness#claude-harness` | C | ✅ `claude` + key giả: Ready; egress `api.anthropic.com -> x-api-key <- ate-secret://…/ANTHROPIC_API_KEY`; lượt hỏi `Invalid API key` (request tới được Anthropic) |
| 3 | `claude` không chọn được một phần tool: gắn cả server, báo trong `status.warnings` `Claude RemoteMCPServer "<name>" does not support partial tool selection` | `#tool-and-skill-support` | D | ✅ Ready, `warnings`: `Claude RemoteMCPServer "kagent-tool-server" does not support partial tool selection: selected [k8s_get_resources], discovered […]` |
| 4 | `codex` chỉ nhận RemoteMCPServer `STREAMABLE_HTTP`, `SSE` bị từ chối | `#tool-and-skill-support` | D | ✅ `Codex RemoteMCPServer "lab31-sse" requires Streamable HTTP` |
| 5 | `codex`/`claude` từ chối gắn một server bằng hai binding: `RemoteMCPServer "<name>" is bound more than once` | `agents/human-in-the-loop#harness-support` | D | ✅ bị từ chối, câu khác docs: `Codex MCP servers … map to the same native name "kagent-tool-server"` |
| 6 | `codex`/`claude` không nhận ModelConfig có `defaultHeaders`, `tls`, `tokenPassthrough` | `#model-provider-support` | D | ✅ `Claude does not support ModelConfig defaultHeaders, TLS, or tokenPassthrough yet` |
| 7 | Subagent trên `codex`/`claude` không được có tool riêng, phải cùng provider với agent cha | `#tool-and-skill-support` | D | ✅ `Claude local agent "looker" cannot contain MCP or nested agent tools yet` |
| 8 | Structured output bị từ chối trên `claude` | `#tool-and-skill-support` | D | ✅ `Harness runtime "claude" does not support structured output` |
| 9 | Harness `kagent` nhận mọi thứ ở trên (đối chứng) | `#tool-and-skill-support` | D | ✅ `kagent-doi-chung` Ready, không warning |
| 10 | `codex` qua endpoint tương thích OpenAI của Gemini biên dịch được nhưng lỗi khi chạy (Gemini không có `/responses`) | lab 11 | — | ✅ đã thấy ở [lab 11](../11-modelconfig/) bước E: biên dịch được, chạy lỗi `404 … /v1beta/openai/responses` |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `agents/agent-harness` (`#choose-a-harness`, `#model-provider-support`, `#tool-and-skill-support`)
- `setup/model-providers/about-model-providers#provider-support-by-harness`

## Chuẩn bị

- kagent đã cài bằng `./scripts/kagent-setup.sh` (có sẵn Harness `codex-default`, `claude-default`), `FAIL: 0` ở verify.
- Không cần key Anthropic/OpenAI: `01-mau.yaml` tạo Secret `lab31-anthropic-gia` chứa key **giả**. Ở bước C, lượt hỏi gửi key giả này tới `api.anthropic.com` và nhận lỗi xác thực — đó là điều cần thấy.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/31-harness-claude-codex/manifests
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  warn() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{.status.warnings}{"\n"}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  egress() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id')
    kubectl ate get egress-policy "session-$sid" --atespace kagent -o json 2>/dev/null \
      | jq -r '.rules[] | (.http // .https) | "\(.hostnames | join(",")) -> \([.effects.replaceHeaders[]? | .header + " <- " + (.credentialUri // "actorJwt")] | join("; "))"'
    del "$sid"; }
  ```

## Các bước

Chạy **theo thứ tự**: 02 cần vật liệu ở 01.

### A — Hai Harness có sẵn

```bash
kubectl -n kagent get harnesses.api.kagent.dev -o json | jq -c '.items[] | {name: .metadata.name, harness: (.spec | keys - ["substrate", "workload"])}'
kubectl apply -f $M/01-mau.yaml
kubectl apply -f $M/02-agents.yaml
sleep 30
```

Mong đợi: `codex-default` → `["codex"]`, `claude-default` → `["claude"]`, `kagent-default` → `["kagent"]`; API nhận cả 10 Agent.

### B — Gemini trên codex/claude

```bash
for a in lab31-codex-gemini lab31-claude-gemini; do echo "== $a"; cond $a | grep -E '^(ResolvedRefs|Compatible|Ready)='; done
```

Mong đợi (nhận định 1): `Compatible=False [UnsupportedConfiguration]`, message nêu provider `Gemini` không được Harness hỗ trợ.

### C — claude + Anthropic (key giả)

```bash
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab31-claude-ok --timeout=300s
cond lab31-claude-ok
egress lab31-claude-ok
ask lab31-claude-ok "Reply with exactly: pong"
```

Mong đợi (nhận định 2): Agent `Ready` (golden snapshot dựng được, không cần gọi model); egress có `api.anthropic.com -> x-api-key <- ate-secret://…/lab31-anthropic-gia/ANTHROPIC_API_KEY` (tên header có thể khác — ghi lại); lượt hỏi lỗi xác thực (kiểu `401 invalid x-api-key`) — request đã tới Anthropic với key giả do gateway chèn.

### D — Ràng buộc của codex/claude và đối chứng kagent

```bash
for a in lab31-claude-mot-phan lab31-codex-sse lab31-codex-hai-binding lab31-claude-header lab31-claude-con-co-tool lab31-claude-schema lab31-kagent-doi-chung; do
  echo "== $a"; cond $a | grep -E '^(ResolvedRefs|Compatible|Ready)='; echo "warnings: $(warn $a)"; done
```

Mong đợi (nhận định 3–9):

- `claude-mot-phan`: **không** bị từ chối — `Ready`, `warnings` có `Claude RemoteMCPServer "kagent-tool-server" does not support partial tool selection`
- `codex-sse`: `Compatible=False`, message về `SSE`/`STREAMABLE_HTTP`
- `codex-hai-binding`: `Compatible=False`, `Codex MCP servers "kagent-tool-server" and "kagent-tool-server" map to the same native name "kagent-tool-server"` (docs ghi `… is bound more than once` — khác câu, cùng ý)
- `claude-header`: `Compatible=False`, message về `defaultHeaders`
- `claude-con-co-tool`: `Compatible=False`, message về subagent có tool
- `claude-schema`: `Compatible=False`, `Harness runtime "claude" does not support structured output`
- `kagent-doi-chung`: `Ready` — Harness `kagent` nhận chọn một phần tool và subagent có tool (subagent dùng ModelConfig Anthropic key giả, nên nếu được gọi tới sẽ lỗi; ở đây chỉ kiểm biên dịch)

Ghi nguyên văn message của từng agent vào bảng Kết quả — đó là tài liệu tra cứu khi chuyển agent sang Harness khác.

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) — [evidence](evidence/2026-11-30-vong1.log). Không có key Anthropic/OpenAI thật: chỉ kiểm phần biên dịch (condition), egress và một lượt hỏi với key giả.

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | 3 Harness mặc định đúng runtime; API nhận cả 10 Agent | ✅ |
| B | Gemini trên codex/claude → `UnsupportedConfiguration` | ✅ |
| C | `claude` + key giả Ready, egress chèn `x-api-key` từ Secret, lượt hỏi `Invalid API key` | ✅ |
| D | 6 ràng buộc đúng như docs (1 câu khác chữ); `kagent` nhận cả | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | D | thông báo của `codex-hai-binding` khác README | runtime dùng câu về "native name" | sửa Mong đợi | hướng dẫn (mong đợi) |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Ràng buộc của từng Harness bị bắt khi biên dịch, thông báo rõ; credential vẫn do gateway chèn cho `claude`

**Nhược điểm / giới hạn**

- Không có key Anthropic/OpenAI nên không so sánh được chất lượng/hành vi lúc chạy của Claude Code và Codex với harness `kagent`

**Tradeoff**

- `codex`/`claude`: tận dụng vòng lặp agent của Codex/Claude Code, đổi lại ít provider và ít tính năng AgentTemplate hơn
- Một AgentTemplate chạy tốt trên `kagent` có thể không biên dịch được khi đổi Harness — cần kiểm condition sau mỗi lần đổi

**Nên dùng khi / Không nên dùng khi**

- Nên: cần đúng agent Claude Code/Codex (coding agent, UC03) với key của hãng
- Không nên: dùng Gemini, hay cần chọn tool chặt chẽ

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 3 | 4 | — | 3 | 3 | — | — | 2 |

- T1 = 3: ràng buộc nhất quán; chưa chạy thật được (không có key)
- T2 = 3: key qua gateway, nhưng `claude` gắn cả server dù chọn một phần tool
- T3 = 4: condition/warning nêu rõ ràng buộc
- T5 = 3: 3 runtime nhưng tính năng không đồng đều
- T6 = 3: phải biết ma trận ràng buộc
- T9 = 2: `codex`/`claude` gắn chặt provider

## Rút ra

- Cập nhật ma trận (RT-09, RT-10, AG-08, MD-03), `danh-gia/use-cases/` UC03 (agent viết code)

## Câu hỏi mở

- Khi có key Anthropic/OpenAI thật: chạy lại bước C với key thật và so sánh một tác vụ trên 3 Harness

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/02-agents.yaml -f $M/01-mau.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
