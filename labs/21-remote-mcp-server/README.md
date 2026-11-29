# Lab 21 — RemoteMCPServer

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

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
| 1 | Controller kết nối server, ghi tên tool vào `status.discoveredTools`; `ACCEPTED` báo kết quả | `examples/documentation-agent#register-the-server-with-kagent` | A | 📄 |
| 2 | Binding chỉ đưa cho model các tool được liệt kê | `operations/debug#missing-mcp-tools` (bước 3) | B | 📄 |
| 3 | Egress tới MCP server được suy ra từ AgentTemplate | `about/substrate-runtime/networking-and-egress#policy-generation` | B, F | 📄 |
| 4 | kagent **không kiểm tra tên tool** trong binding: sai tên vẫn Ready, chỉ hỏng lúc chạy | `examples/documentation-agent` (cảnh báo) | C | 📄 |
| 5 | Sandbox **không phân giải tên ngắn** (`svc.ns`); phải dùng `…svc.cluster.local` — trong khi ví dụ documentation-agent lại dùng tên ngắn | `get-started/your-first-mcp-tool#bind-your-own-mcp-server` | D | 📄 (docs tự mâu thuẫn) |
| 6 | Server không trả lời → agent vẫn chạy, bỏ toolset đó, log worker có `omitting toolset for this invocation` | `operations/debug#missing-mcp-tools` | D | 📄 |
| 7 | Header lấy từ Secret do egress gateway chèn; không nằm trong Actor | `get-started/your-first-mcp-tool`, CRD `RemoteMCPServer` (`headersFrom`) | E | 📄 |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `get-started/your-first-mcp-tool`, `skills-and-mcp/about-tools`, `examples/documentation-agent`, `operations/debug#missing-mcp-tools`
- SDK MCP Python 2.x (`MCPServer`, trước đây là `FastMCP`): <https://py.sdk.modelcontextprotocol.io/v2/migration/>

## Chuẩn bị
- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- Pod trong cluster ra được Internet (cài `mcp` từ PyPI ở bước A; gọi `mcp.deepwiki.com` ở bước F).
- Ví dụ documentation-agent của docs (doc2vec + Qdrant) **không làm ở đây**: doc2vec chỉ hỗ trợ embedding OpenAI/Azure
  (có thể trỏ `OPENAI_BASE_URL` sang endpoint tương thích OpenAI của Gemini, nhưng chưa kiểm chứng với image MCP 2.11.0
  mà docs ghim). Bước F dùng DeepWiki thay thế cho cùng mục đích: agent hỏi đáp dựa trên tài liệu.
- Server ở `01-mcp-server.yaml` đã chạy thử ở máy local (SDK `mcp` 2.3.0): `initialize` → `tools/list` (3 tool) →
  `tools/call cong_hai_so(40, 2)` = `42.0`, kể cả với header `Host: lab21-mcp.lab21.svc.cluster.local:8000`.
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
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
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
ask lab21-tu-dung "Bay gio la may gio tren server MCP?"
egress lab21-tu-dung
```
Mong đợi (nhận định 2, 3):
- Câu 1: `42.5` và lời chào có câu `…MCP server tu dung cua lab 21` (chứng tỏ gọi thật 2 tool)
- Câu 2: agent nói **không có tool** xem giờ (`gio_server` có trên server nhưng không có trong binding)
- `egress`: 3 dòng — `kagent-controller… -> authorization <- actorJwt`,
  `generativelanguage.googleapis.com -> x-goog-api-key <- …`, và **`lab21-mcp.lab21.svc.cluster.local`**

### C — Tên tool viết sai
```bash
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab21-ten-sai --timeout=120s; cond lab21-ten-sai
kubectl -n kagent get agents.api.kagent.dev lab21-ten-sai -o jsonpath='warnings={.status.warnings}{"\n"}'
ask lab21-ten-sai "Dung tool de tinh 1 cong 1."
```
Mong đợi (nhận định 4): Agent **`Ready=True`**, không có warning; lượt hỏi: agent nói không có tool (hoặc tự tính, không gọi tool).

### D — URL tên ngắn
```bash
cond lab21-ten-ngan
ask lab21-ten-ngan "Hay chao ban Nam bang tool cua ban."
kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers --tail=-1 | grep "omitting toolset" | tail -2
```
Mong đợi (nhận định 5, 6): Agent Ready; lượt hỏi **không** gọi được tool `chao` (không có câu `…lab 21`); log worker có
`failed to discover MCP tools; omitting toolset for this invocation` với lỗi kiểu `no such host` cho `lab21-mcp.lab21`.
Nếu tên ngắn lại chạy được → ghi lại: docs nói sai ở trang your-first-mcp-tool.

### E — Header từ Secret
```bash
ask lab21-inspect "Call the mcp_inspect tool with the input 'lab21' and return its raw output."
T=$(kubectl ate get actor-template --atespace kagent 2>/dev/null | awk '$2 ~ /^lab21-inspect-/ {print $2; exit}')
kubectl ate get actor-template "$T" --atespace kagent -o json 2>/dev/null | grep -c 'token-thu-nghiem-lab21'
egress lab21-inspect
```
Mong đợi (nhận định 7):
- Output của `mcp_inspect` có `X-Lab21-Token: token-thu-nghiem-lab21` và `X-Lab21-Plain: gia-tri-cong-khai` — server nhận được cả hai
- `grep -c` trên ActorTemplate: `0` — giá trị Secret không nằm trong Actor
- `egress`: dòng `kagent-tools.kagent.svc.cluster.local -> x-lab21-token <- ate-secret://…/lab21-mcp-token/token`
  (header từ Secret được gateway chèn; header giá trị thường có thể không hiện ở đây — ghi lại)

Lưu ý: `mcp_inspect` trả lại header cho agent, nên giá trị đi vào lịch sử hội thoại. Đừng dùng tool này với token thật.

### F — MCP server bên ngoài: hỏi đáp tài liệu repo GitHub
```bash
ask lab21-deepwiki "Theo tai lieu cua repo kagent-dev/kagent, Harness la gi?"
ask lab21-deepwiki "Theo tai lieu cua repo kagent-dev/kagent, cach cau hinh Istio ambient mTLS la gi?"
egress lab21-deepwiki
```
Mong đợi (nhận định 3): câu 1 trả lời dựa trên tài liệu của repo (có thể chậm vài chục giây); câu 2 nói tài liệu
**không đề cập** thay vì tự bịa; `egress` có `mcp.deepwiki.com` (không có header được chèn).

## Kết quả
*(điền sau khi chạy — dán output vào `evidence/`)*

| Bước | Thấy gì | Khớp mong đợi? |
|---|---|:---:|
| A | | |
| B | | |
| C | | |
| D | | |
| E | | |
| F | | |

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
-

**Nhược điểm / giới hạn**
-

**Tradeoff**
- Lỗi MCP không chặn agent (bỏ toolset, vẫn trả lời) → agent sẵn sàng hơn, nhưng lỗi dễ bị bỏ sót

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| MCP server tự dựng sẵn sàng (pip + khởi động) | bước A, rollout | | | |
| Lượt hỏi gọi 2 tool | bước B | | | |
| Lượt hỏi qua DeepWiki | bước F | | | |

## Rút ra
- Cập nhật ma trận (TL-04, EG-01, EG-03), `docs/troubleshooting.md` (tên tool sai, tên ngắn), UC04 (DeepWiki thay doc2vec)

## Câu hỏi mở
-

## Dọn dẹp
```bash
kubectl delete -f $M/03-agents.yaml -f $M/02-remotemcpservers.yaml -f $M/01-mcp-server.yaml --ignore-not-found
kagent agent session list          # còn Session nào thì: del <ID>
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
