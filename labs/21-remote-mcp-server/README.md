# Lab 21 — RemoteMCPServer

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (2 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Dựng một MCP server của riêng mình trong cluster (Python, SDK `mcp` chính thức) và gắn cho agent
- Chọn một phần tool; xem egress được suy ra từ binding
- Những lỗi "im lặng" của MCP: tên tool viết sai, URL tên ngắn
- Header kèm theo request (`headersFrom`, Secret được egress gateway chèn)
- Gắn một MCP server bên ngoài cluster (DeepWiki) làm agent hỏi đáp tài liệu — thay cho ví dụ documentation-agent

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-04`, `EG-01`, `EG-03`, `MD-04` · Use case: UC01, UC04

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Controller kết nối server, ghi tên tool vào `status.discoveredTools`; `ACCEPTED` báo kết quả | `examples/documentation-agent#register-the-server-with-kagent` | A | ✅ `lab21-mcp`: `Accepted=True`, `chao,cong_hai_so,gio_server`; DeepWiki 3 tool; `lab21-inspect` 126 tool |
| 2 | Binding chỉ đưa cho model các tool được liệt kê | `operations/debug#missing-mcp-tools` (bước 3) | B | ✅ agent liệt kê `cong_hai_so`, `chao` + 7 built-in, không có `gio_server` |
| 3 | Egress tới MCP server được suy ra từ AgentTemplate | `about/substrate-runtime/networking-and-egress#policy-generation` | B, F | ✅ policy của Actor có `lab21-mcp.lab21.svc.cluster.local`, `mcp.deepwiki.com`, `kagent-tools…` — không cần khai báo |
| 4 | kagent **không kiểm tra tên tool** trong binding: sai tên vẫn Ready, chỉ hỏng lúc chạy | `examples/documentation-agent` (cảnh báo) | C | ✅ `Ready=True`, không warning; tool viết sai tên lặng lẽ biến mất (chỉ còn built-in) |
| 5 | Sandbox **không phân giải tên ngắn** (`svc.ns`); phải dùng `…svc.cluster.local` — trong khi ví dụ documentation-agent lại dùng tên ngắn | `get-started/your-first-mcp-tool#bind-your-own-mcp-server` | D | ✅ worker: `lookup lab21-mcp.lab21 … ` thất bại; nhưng controller (trong pod) phân giải được → RemoteMCPServer vẫn `Accepted=True`. Ví dụ documentation-agent của docs **sai** (❌ docs) |
| 6 | Server không trả lời → agent vẫn chạy, bỏ toolset đó, log worker có `omitting toolset for this invocation` | `operations/debug#missing-mcp-tools` | D | ✅ đúng log; agent còn **bịa** là đã dùng tool để chào |
| 7 | Header lấy từ Secret do egress gateway chèn; không nằm trong Actor | `get-started/your-first-mcp-tool`, CRD `RemoteMCPServer` (`headersFrom`) | E | ✅ policy: `x-lab21-token <- ate-secret://…/lab21-mcp-token/token`; ActorTemplate không chứa giá trị; server nhận header (`mcp_inspect` che giá trị `[REDACTED]`) |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `get-started/your-first-mcp-tool`, `skills-and-mcp/about-tools`, `examples/documentation-agent`, `operations/debug#missing-mcp-tools`
- SDK MCP Python 2.x (`MCPServer`, trước đây là `FastMCP`): <https://py.sdk.modelcontextprotocol.io/v2/migration/>

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Pod trong cluster ra được Internet (cài `mcp` từ PyPI ở bước A; gọi `mcp.deepwiki.com` ở bước F).
- Ví dụ documentation-agent của docs (doc2vec + Qdrant) **không làm ở đây**: doc2vec chỉ hỗ trợ embedding OpenAI/Azure (có thể trỏ `OPENAI_BASE_URL` sang endpoint tương thích OpenAI của Gemini, nhưng chưa kiểm chứng với image MCP 2.11.0 mà docs ghim). Bước F dùng DeepWiki thay thế cho cùng mục đích: agent hỏi đáp dựa trên tài liệu.
- Server ở `01-mcp-server.yaml` đã chạy thử ở máy local (SDK `mcp` 2.3.0): `initialize` → `tools/list` (3 tool) → `tools/call cong_hai_so(40, 2)` = `42.0`, kể cả với header `Host: lab21-mcp.lab21.svc.cluster.local:8000`.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/21-remote-mcp-server/manifests
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # Trạng thái một RemoteMCPServer: xem_mcp <ten>
  xem_mcp() { kubectl -n kagent get remotemcpservers.api.kagent.dev "$1" -o json | jq -r '"\(.metadata.name): Accepted=\([.status.conditions[]? | select(.type == "Accepted") | .status][0]) tools=\([.status.discoveredTools[]?.name] | join(","))"'; }
  # Egress policy của Actor khi agent có Session: egress <agent>
  egress() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id')
    kubectl ate get egress-policy "session-$sid" --atespace kagent -o json 2>/dev/null \
      | jq -r '.rules[] | (.http // .https) | "\(.hostnames | join(",")) -> \([.effects.replaceHeaders[]? | .header + " <- " + (.credentialUri // "actorJwt")] | join("; "))"'
    del "$sid"; }
  ```

## Các bước

Chạy **theo thứ tự**: 02 cần server ở 01; 03 cần các RemoteMCPServer ở 02.

### A — Dựng MCP server và đăng ký với kagent

```bash
kubectl apply -f $M/01-mcp-server.yaml
kubectl -n lab21 rollout status deploy/lab21-mcp --timeout=300s
kubectl -n lab21 logs deploy/lab21-mcp --tail=5
kubectl apply -f $M/02-remotemcpservers.yaml
sleep 20
kubectl -n kagent get remotemcpservers.api.kagent.dev
for s in lab21-mcp lab21-mcp-ten-ngan lab21-deepwiki lab21-inspect; do xem_mcp $s; done
```

Mong đợi (nhận định 1):

- rollout xong sau khoảng 30–90 s (pod tải `mcp` từ PyPI); log có `Uvicorn running on http://0.0.0.0:8000`
- `lab21-mcp`: `Accepted=True tools=chao,cong_hai_so,gio_server` (thứ tự có thể khác)
- `lab21-mcp-ten-ngan`: ghi lại — controller chạy trong pod nên có thể **vẫn** `Accepted=True` dù URL là tên ngắn
- `lab21-deepwiki`: `tools=ask_wiki_question,read_wiki_contents,read_wiki_structure`
- `lab21-inspect`: 126 tool của kagent-tool-server (cùng server, khác cách gửi header)

### B — Chọn tool và egress

```bash
kubectl apply -f $M/03-agents.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab21-tu-dung agents.api.kagent.dev/lab21-deepwiki agents.api.kagent.dev/lab21-inspect --timeout=300s
ask lab21-tu-dung "Dung tool de tinh 12.5 cong 30, roi chao ban Nam."
ask lab21-tu-dung "List the exact names of every tool you can call, one per line, nothing else."
egress lab21-tu-dung
```

Mong đợi (nhận định 2, 3):

- Câu 1: `42.5` và lời chào có câu `…MCP server tu dung cua lab 21` (chứng tỏ gọi thật 2 tool)
- Câu 2: danh sách có `chao`, `cong_hai_so` (cùng 7 built-in tool), **không có** `gio_server` — tool này có trên server nhưng không có trong binding. (Đừng hỏi "mấy giờ trên server": agent sẽ dùng built-in `bash` chạy `date` trong sandbox rồi trả lời như thật.)
- `egress`: 3 dòng — `kagent-controller… -> authorization <- actorJwt`, `generativelanguage.googleapis.com -> x-goog-api-key <- …`, và **`lab21-mcp.lab21.svc.cluster.local`**

### C — Tên tool viết sai

```bash
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab21-ten-sai --timeout=120s; cond lab21-ten-sai
kubectl -n kagent get agents.api.kagent.dev lab21-ten-sai -o jsonpath='warnings={.status.warnings}{"\n"}'
ask lab21-ten-sai "List the exact names of every tool you can call, one per line, nothing else."
```

Mong đợi (nhận định 4): Agent **`Ready=True`**, không có warning; danh sách tool **không có** `cong_hai_so` (chỉ có 7 built-in tool) — binding ghi sai tên thì tool lặng lẽ biến mất. (Hỏi "tính 1 cộng 1" thì agent dùng `bash` tự tính, không lộ ra lỗi.)

### D — URL tên ngắn

```bash
cond lab21-ten-ngan
ask lab21-ten-ngan "Hay chao ban Nam bang tool cua ban."
kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers --tail=-1 | grep "omitting toolset" | tail -2
```

Mong đợi (nhận định 5, 6): Agent Ready; lượt hỏi **không** gọi được tool `chao` (không có câu `…lab 21` — agent có thể vẫn nói "đã dùng tool"); log worker có `failed to discover MCP tools; omitting toolset for this invocation` với lỗi kiểu `no such host` cho `lab21-mcp.lab21`. Nếu tên ngắn lại chạy được → ghi lại: docs nói sai ở trang your-first-mcp-tool.

### E — Header từ Secret

```bash
ask lab21-inspect "Call the mcp_inspect tool with the input 'lab21' and return its raw output."
T=$(kubectl ate get actor-template --atespace kagent 2>/dev/null | awk '$2 ~ /^lab21-inspect-/ {print $2; exit}')
kubectl ate get actor-template "$T" --atespace kagent -o json 2>/dev/null | grep -c 'token-thu-nghiem-lab21'
egress lab21-inspect
```

Mong đợi (nhận định 7):

- Output của `mcp_inspect` có `X-Lab21-Plain: gia-tri-cong-khai` và `X-Lab21-Token` với giá trị bị tool **che** thành `[REDACTED]` (cũng như `Mcp-Session-Id`) — server nhận được cả hai header
- `grep -c` trên ActorTemplate: `0` — giá trị Secret không nằm trong Actor
- `egress`: dòng `kagent-tools.kagent.svc.cluster.local -> x-lab21-token <- ate-secret://…/lab21-mcp-token/token` (header từ Secret được gateway chèn; header giá trị thường có thể không hiện ở đây — ghi lại)

Lưu ý: `mcp_inspect` che giá trị các header nhạy cảm trước khi trả cho agent; dù vậy vẫn đừng thử với token thật.

### F — MCP server bên ngoài: hỏi đáp tài liệu repo GitHub

```bash
ask lab21-deepwiki "Theo tai lieu cua repo kagent-dev/kagent, Harness la gi?"
ask lab21-deepwiki "Theo tai lieu cua repo kagent-dev/kagent, cach cau hinh Istio ambient mTLS la gi?"
egress lab21-deepwiki
```

Mong đợi (nhận định 3): câu 1 trả lời dựa trên tài liệu của repo (có thể chậm vài chục giây); câu 2 nói tài liệu **không đề cập** thay vì tự bịa; `egress` có `mcp.deepwiki.com` (không có header được chèn).

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log).

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | server lên sau 11 s (`Uvicorn running`); 4 RemoteMCPServer `Accepted=True`, kể cả URL tên ngắn | ✅ |
| B | `42.5` + lời chào "…MCP server tự dựng của lab 21"; danh sách tool không có `gio_server`; egress 3 đích | ✅ |
| C | `Ready=True`, `warnings=` rỗng; chỉ còn 7 built-in tool | ✅ |
| D | agent Ready, trả lời "đã dùng tool để chào" nhưng không có câu "lab 21"; worker: `omitting toolset`, lookup `lab21-mcp.lab21` thất bại | ✅ |
| E | `X-Lab21-Plain: gia-tri-cong-khai`, `X-Lab21-Token: [REDACTED]`; ActorTemplate: `0`; egress chèn `x-lab21-token` từ Secret | ✅ |
| F | DeepWiki trả lời Harness đúng tài liệu (15 s); câu Istio → "tài liệu chưa cung cấp"; egress `mcp.deepwiki.com` | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | B | hỏi "mấy giờ trên server MCP" → agent trả một giờ cụ thể | agent dùng built-in `bash` chạy `date` trong sandbox rồi nói là giờ của server | hỏi agent liệt kê tên tool, kiểm có/không có `gio_server` | hướng dẫn |
| vòng 1 | C | "tính 1 cộng 1" → agent tự tính bằng `bash`, không lộ lỗi tên tool | như trên | liệt kê tên tool | hướng dẫn |
| vòng 1 | E | README ghi `mcp_inspect` in giá trị token; thực tế `[REDACTED]` | tool che header nhạy cảm (cả `Mcp-Session-Id`) | sửa Mong đợi và lời lưu ý | hướng dẫn (mong đợi) |
| vòng 2 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Gắn MCP server riêng hay công khai (DeepWiki) chỉ bằng một RemoteMCPServer; egress tự suy ra từ binding
- Header bí mật được gateway chèn, không nằm trong Actor; `mcp_inspect` còn che giá trị

**Nhược điểm / giới hạn**

- Lỗi im lặng: tên tool sai, URL tên ngắn — agent vẫn Ready, còn có thể bịa là đã dùng tool
- Controller và sandbox phân giải DNS khác nhau → `Accepted=True` không chứng minh agent gọi được; ví dụ trong docs dùng tên ngắn
- Built-in `bash` che lấp thiếu tool (agent tự làm bằng `bash` thay vì báo)

**Tradeoff**

- Lỗi MCP không chặn agent (bỏ toolset, vẫn trả lời) → agent sẵn sàng hơn, nhưng lỗi dễ bị bỏ sót

**Nên dùng khi / Không nên dùng khi**

- Nên: mở rộng agent bằng MCP server có sẵn; luôn dùng tên DNS đầy đủ, kiểm bằng cách hỏi agent liệt kê tool
- Không nên: tin `Accepted=True`/`Ready=True` là đủ — phải thử gọi tool thật

**Điểm** (✅ có evidence)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 4 | 2 | — | 4 | 3 | — | — | — |

- T1 = 3: 7/7 nhận định khớp, nhưng ví dụ documentation-agent trong docs dùng URL hỏng trong sandbox
- T2 = 4: header bí mật chèn ở gateway, Actor không giữ; `mcp_inspect` che giá trị
- T3 = 2: lỗi im lặng (tên sai, DNS) — chỉ thấy trong log worker, condition không báo
- T5 = 4: MCP chuẩn, server nội bộ hay công khai đều gắn được
- T6 = 3: dựng server nhanh; dễ hiểu nhầm vì agent bịa đã gọi tool

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| MCP server tự dựng sẵn sàng (pip + khởi động) | bước A, rollout | 2 | ~11 s | python:3.12-slim, `mcp==2.3.0` |
| Lượt hỏi gọi 2 tool (`ask`, gồm tạo/xoá Session) | bước B | 2 | 4,5 s · 4,7 s | Gemini `gemini-3.5-flash-lite` |
| Lượt hỏi qua DeepWiki | bước F | 4 | 14,3 – 15,1 s | `mcp.deepwiki.com` |

## Rút ra

- Cập nhật ma trận (TL-04, EG-01, EG-03), `docs/troubleshooting.md` (tên tool sai, tên ngắn), UC04 (DeepWiki thay doc2vec)

## Câu hỏi mở

- Có cách cho condition của Agent báo tool trong binding không tồn tại không (hiện chỉ lộ ra lúc chạy)

## Dọn dẹp

```bash
kubectl delete -f $M/03-agents.yaml -f $M/02-remotemcpservers.yaml -f $M/01-mcp-server.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
