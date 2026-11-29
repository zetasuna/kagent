# Lab 22 — Subagent và gọi agent khác

> Trạng thái: ⬜ hướng dẫn sẵn sàng, chưa chạy · Ngày: — · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` · Model: Gemini

## Mục tiêu
- Dựng agent điều phối + 2 agent chuyên môn bằng `subAgent`, xem cách chuyển lượt (hand-off)
- Kiểm 4 luật của cây subagent và lỗi khi thiếu template
- So sánh với cách thứ hai: agent gọi agent khác qua `invoke_agent` của kagent MCP server (`kagent-api`)

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-06`, `TL-07` · Use case: UC01

## Nhận định cần kiểm chứng
Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Subagent **nhận luôn cuộc hội thoại**: chuyên gia trả lời bằng giọng của nó, không trả kết quả về agent cha | `examples/agent-delegation#about-subagent-bindings` | B | 📄 |
| 2 | Hand-off không chỉ trong một lượt: chuyên gia giữ hội thoại; muốn gặp chuyên gia khác phải tạo Session mới | `examples/agent-delegation#watch-the-hand-off` | B | 📄 |
| 3 | **Docs tự mâu thuẫn**: `about/core-concepts` viết agent cha "gets the answer, and carries on" và hội thoại ở lại agent được gọi | `about/core-concepts#subagent-tools` | B | 📄 (ngược với 1) |
| 4 | Cả cây chạy trong **một Actor**; chuyên gia không cần Agent/Harness riêng | `skills-and-mcp/about-tools#subagents-as-tools` | B | 📄 |
| 5 | Vi phạm luật cây (lồng 2 cấp, vòng lặp, dùng lại template, trùng tên binding) → `Compatible=False [UnsupportedConfiguration]`, chặn trước khi có revision | `skills-and-mcp/about-tools#subagent-tree-rules` | C | 📄 |
| 6 | Template không tồn tại → `ResolvedRefs=False [ReferenceResolutionFailed]` | `skills-and-mcp/about-tools#subagent-tree-rules` | C | 📄 |
| 7 | Xoá chuyên gia đang được gắn làm hỏng agent cha (`not found`, `blocked by ResolvedRefs`); tạo lại thì tự hồi phục | `examples/agent-delegation#clean-up` | D | 📄 |
| 8 | Helm cài sẵn RemoteMCPServer `kagent-api` (controller `:8083/mcp`) có `invoke_agent`; agent gắn nó gọi được agent khác và **nhận kết quả về** | `sandboxes/agent-sandbox-tools`, `examples/agents-via-mcp#mcp-tool-reference` | E | 📄 |
| 9 | Agent được gọi qua `invoke_agent` chạy trong Session/Actor riêng — Session đó có bị dọn không, ai là creator: docs không nói | — | E | ❓ |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `examples/agent-delegation`, `skills-and-mcp/about-tools#subagents-as-tools`, `about/core-concepts#subagent-tools`
- `examples/agents-via-mcp` (bảng tool của kagent MCP server), `sandboxes/agent-sandbox-tools` (RemoteMCPServer `kagent-api`)

## Chuẩn bị
- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- `grpcurl` (đã cài ở lab 14; nếu chưa: `sudo dnf install -y grpcurl`) — chỉ dùng ở bước E để xem creator của Session.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/22-subagent/manifests
  ms() { date +%s%3N; }
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force "${@:2}" >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }       # S=$(moi <agent>)
  noi() { kagent agent invoke --session "$1" --task "$2"; }                                  # noi $S "cau hoi"
  actors() { kubectl ate get actors --atespace kagent 2>/dev/null | awk 'NR == 1 || /lab22/'; }
  ```

## Các bước
Chạy **theo thứ tự**: 02, 03 cần template ở 01; bước E dùng Agent `lab22-reviewer` của 01.

### A — Chuyên gia và agent điều phối
```bash
kubectl apply -f $M/01-chuyen-gia.yaml -f $M/02-dieu-phoi.yaml
kagent agent template list
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab22-coordinator agents.api.kagent.dev/lab22-reviewer --timeout=300s
cond lab22-coordinator
```
Mong đợi: có 3 template `lab22-*`; `lab22-coordinator` đủ 5 condition `True` (Accepted, EgressPoliciesApplied,
ResolvedRefs, Compatible, Ready) dù 2 chuyên gia **không** có Agent riêng trong cây.

### B — Hand-off
```bash
S=$(moi lab22-coordinator); echo "S=$S"
noi $S "The checkout service is returning 503s. Investigate."
noi $S "Who are you? Answer with just your label."
noi $S "Transfer me back to the coordinator. Who are you now? Answer with just your label."
actors
del $S
S=$(moi lab22-coordinator)
noi $S "Research why checkout returns 503s, then have the reviewer check your conclusion, and finally summarize both yourself as COORDINATOR."
del $S
```
Mong đợi (nhận định 1–4):
- Câu 1: trả lời bắt đầu bằng `RESEARCHER:` — chuyên gia nói thẳng với người dùng, agent điều phối không xen vào
- Câu 2: `RESEARCHER` — hội thoại **ở lại** với chuyên gia
- Câu 3: ghi lại — chuyên gia có chuyển về được agent cha không (docs không nói; khuyên tạo Session mới)
- `actors`: chỉ **một** Actor gắn template `lab22-coordinator-…` cho Session này, không có Actor nào của researcher
- Session thứ hai (cần cả 2 chuyên gia): theo agent-delegation thì câu trả lời dừng ở chuyên gia đầu tiên
  (`RESEARCHER:`), **không** có phần `COORDINATOR:` tổng hợp. Nếu có → core-concepts đúng, agent-delegation sai

### C — Luật của cây subagent
```bash
kubectl apply -f $M/03-vi-pham.yaml
sleep 20
for a in lab22-long-2-cap lab22-vong lab22-dung-lai lab22-trung-ten lab22-thieu; do echo "== $a"; cond $a; done
kubectl -n kagent get agents.api.kagent.dev lab22-long-2-cap -o jsonpath='revision={.status.latestSuccessfulRevision}{"\n"}'
```
Mong đợi (nhận định 5, 6): `kubectl apply` **nhận** cả 5 Agent (API không chặn, kể cả trùng tên binding).
- 4 agent đầu: `Compatible=False [UnsupportedConfiguration]`, message nêu luật bị vi phạm; `Ready=False` bị chặn theo
  (ghi lại `lab22-vong` báo vòng lặp hay lồng cấp — template tự gắn chính nó vi phạm cả hai)
- `lab22-thieu`: `ResolvedRefs=False [ReferenceResolutionFailed]`, message có `lab22-khong-ton-tai`
- `revision=` trống: chưa có revision nào được dựng

### D — Xoá chuyên gia đang được gắn
```bash
kubectl -n kagent delete agenttemplates.api.kagent.dev lab22-researcher
sleep 10; cond lab22-coordinator
kubectl apply -f $M/01-chuyen-gia.yaml
t=$(ms); kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab22-coordinator --timeout=300s; echo "hoi phuc sau $(( $(ms) - t )) ms"
```
Mong đợi (nhận định 7): `ResolvedRefs=False`, message `resolve AgentTemplate "lab22-researcher": not found`;
`Compatible`, `Ready` báo `blocked by ResolvedRefs`. Tạo lại → `Ready` trong vài giây. (Các agent ở bước C gắn
`lab22-researcher` cũng đổi condition — không ảnh hưởng.)

### E — Gọi agent khác qua `invoke_agent`
```bash
kubectl -n kagent get remotemcpservers.api.kagent.dev kagent-api -o jsonpath='{.spec.url} timeout={.spec.timeout}{"\n"}{.status.discoveredTools[*].name}{"\n"}'
kubectl apply -f $M/04-goi-qua-mcp.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab22-goi-mcp --timeout=300s
S=$(moi lab22-goi-mcp); echo "S=$S"
t=$(ms); noi $S "Conclusion to check: checkout returns 503 because the database is down. Evidence: CPU on the checkout pods is at 95%."; echo "$(( $(ms) - t )) ms"
actors
kagent agent session list
grpcurl -plaintext -d '{"allCreators":true}' localhost:8083 kagent.api.v1.SessionService/ListSessions | jq -r '.sessions[]? | "\(.id) creator=\(.creator)"'
```
Mong đợi (nhận định 8, 9):
- `kagent-api` trỏ `http://kagent-controller.kagent.svc.cluster.local:8083/mcp`, `timeout=30s`, có `invoke_agent`
- Câu trả lời bắt đầu bằng `COORDINATOR-MCP:`, **trích lại** lời `REVIEWER: …` (nhận xét CPU không chứng minh
  database sập) rồi thêm nhận định riêng — kết quả **quay về** agent gọi, khác bước B
- `actors`: **hai** Actor — một của `lab22-goi-mcp`, một của `lab22-reviewer`
- Ghi lại: Session của `lab22-reviewer` có còn trong danh sách không, creator là ai (`admin@kagent.dev` hay danh tính
  của Actor). Nếu lượt hỏi lỗi timeout: lượt của reviewer vượt `timeout: 30s` của `kagent-api`
```bash
del $S
# Session con do invoke_agent tạo: lấy ID + creator ở lệnh grpcurl trên, rồi xoá
# del <ID> --user-id <creator>
```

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

| | `subAgent` | `invoke_agent` qua `kagent-api` |
|---|---|---|
| Kết quả | chuyên gia nhận hội thoại | quay về agent gọi |
| Actor / sandbox | chung một | mỗi agent một |
| Khai báo | AgentTemplate, không cần Agent | cần Agent + Harness riêng |
| Giới hạn | lồng 1 cấp, không dùng lại template | timeout 30 s của `kagent-api`; Session con phải tự dọn |

**Nên dùng khi / Không nên dùng khi**
-

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| — | — | — | — | — | — | — | — | — |

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Hồi phục sau khi tạo lại template | bước D | | | |
| Một lượt gọi qua `invoke_agent` (gồm tạo Session con) | bước E | | | |

## Rút ra
- Cập nhật ma trận (TL-06, TL-07), `danh-gia/ket-luan.md` nếu docs mâu thuẫn được xác nhận, UC01

## Câu hỏi mở
- Agent gắn `invoke_agent` có thể gọi chính nó hoặc gọi vòng — không có luật nào chặn như cây subagent (không thử trong lab này vì tốn token)

## Dọn dẹp
```bash
kagent agent session list          # còn Session nào thì: del <ID>   (Session con: del <ID> --user-id <creator>)
kubectl delete -f $M/04-goi-qua-mcp.yaml -f $M/03-vi-pham.yaml -f $M/02-dieu-phoi.yaml --ignore-not-found
kubectl delete -f $M/01-chuyen-gia.yaml --ignore-not-found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
