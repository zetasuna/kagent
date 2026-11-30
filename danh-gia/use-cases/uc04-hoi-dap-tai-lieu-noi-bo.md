# UC04 — Hỏi đáp trên tài liệu nội bộ (RAG)

> Kết luận: ⬜ chưa đánh giá · Sơ bộ theo tài liệu: 🟡 dùng có điều kiện

## Bối cảnh

Nhân viên hỏi agent về tài liệu nội bộ (runbook, wiki). Agent tìm đoạn liên quan rồi trả lời kèm nguồn, và nhớ sở thích của từng người (ví dụ: muốn trả lời ngắn). Mẫu tham chiếu: `examples/documentation-agent` (crawl docs → MCP server → agent).

## Yêu cầu

| Loại | Yêu cầu |
|---|---|
| Chức năng | Truy hồi theo ngữ nghĩa; trích nguồn; nhớ theo người dùng |
| Bảo mật | Chỉ người được phép mới hỏi được; chia sẻ câu trả lời có thời hạn |
| Chi phí | Kiểm soát token khi hội thoại dài |

## Tính năng liên quan

TL-04, TL-12, TL-13, MD-01, EG-02, IF-01, IF-05, IF-07, SE-03, SC-01.

## Đánh giá sơ bộ (📄)

**Điểm mạnh**

- Docs có hướng dẫn mẫu đầy đủ (`examples/documentation-agent`). Truy hồi tách ra thành MCP server nên thay được backend tìm kiếm.
- Memory dài hạn theo từng cặp agent+user, dùng pgvector (`agents/agent-memory`).
- Compaction giúp giới hạn context khi hội thoại dài (`agents/context-management`).

**Rủi ro**

- Memory **không phải** kho tài liệu: đó là trí nhớ theo cặp agent+user, vector cắt về 768 chiều, không thay được backend. Truy hồi tài liệu vẫn phải qua MCP server riêng (`agents/agent-memory#known-limitations`).
- Embedding phải là provider mà harness `kagent` hỗ trợ. Embedding của Gemini chưa có ví dụ trong docs (❓) — nhưng mã nguồn v1.0.1 có provider `gemini` (gọi `EmbedContent`, 768 chiều) và API Gemini trả 768 chiều cho `gemini-embedding-001`/`-2` (lúc soạn lab 26).
- Ví dụ `examples/documentation-agent` dùng doc2vec, mà doc2vec chỉ hỗ trợ embedding OpenAI/Azure → với homelab chỉ có Gemini, lab 21 thay bằng MCP server DeepWiki (hỏi đáp tài liệu repo GitHub công khai).
- Auth mặc định `insecure` và token share không hết hạn nếu client không đặt `ttl` (`agents/share-a-session`).

## Trọng số tiêu chí

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 10 | 15 | 5 | 10 | 20 | 15 | 5 | 15 | 5 |

## Cần kiểm chứng

- [x] Agent hỏi đáp dựa trên tài liệu qua MCP server bên ngoài (DeepWiki, thay doc2vec) — lab 21 bước F ✅: trả lời đúng theo tài liệu (15 s), câu ngoài tài liệu → "tài liệu chưa cung cấp"; egress `mcp.deepwiki.com` tự suy ra từ AgentTemplate
- [x] Bật memory với embedding Gemini, xác nhận agent nhớ qua các Session — lab 26 ✅: `gemini-embedding-001` (768 chiều); Session mới nhớ thông tin của Session trước; tách theo agent + user (agent khác, user khác không đọc được)
- [x] Compaction: token giảm bao nhiêu với hội thoại dài — lab 27 ✅: 10 lượt giảm 34 % token so với không nén, vẫn nhớ thông tin lượt 1; token của summarizer không hiện trong usage
- [x] Share có `ttl` và share không đặt `ttl` — lab 14 ✅: không `ttl` thì không hết hạn; `ttl` 30 s hết hạn đúng; share chỉ đọc; `shareMaxTtl` dương giới hạn được

## Kết luận

*(điền sau lab)*
