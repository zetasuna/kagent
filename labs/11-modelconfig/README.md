# Lab 11 — ModelConfig và ModelProviderConfig

> Trạng thái: ✅ xong (trừ prompt caching — không có key Anthropic) · Ngày: 2026-11-26 · Phiên bản: kagent 1.0.1 / Substrate 1.0.1 · Harness: `kagent` (+ `codex`, `claude` để thử ràng buộc) · Model: Gemini

## Mục tiêu
- Cấu hình Gemini qua `providers.default` của chart và qua ModelConfig viết tay
- Xác nhận API key không nằm trong Actor (credential injection ở egress gateway)
- Thử ModelProviderConfig tự khám phá model qua endpoint tương thích OpenAI của Gemini
- Quan sát lỗi khi ModelConfig không hợp harness

## Tính năng được phủ
ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `MD-01`, `MD-02`, `MD-03`, `MD-04`, `MD-05`, `MD-06`, `MD-07`, `AG-08`, `EG-01` · Use case: UC01, UC04

## Nhận định cần kiểm chứng

| # | Nhận định | Nguồn | Kết quả |
|---|---|---|:---:|
| 1 | Gemini chỉ chạy trên harness `kagent` và `byo` | `agents/agent-harness#model-provider-support` | ✅ codex/claude: `Compatible=False [UnsupportedConfiguration]` |
| 2 | API key do gateway chèn vào header, Actor không giữ key | `setup/model-providers/about-model-providers#credential-injection` | ✅ Actor chỉ thấy placeholder `kagent-credential-injected` ([B](evidence/2026-11-26-b-credential-injection.txt)) |
| 3 | ModelProviderConfig ở v1alpha3 chỉ nhận type `OpenAI` | `operations/upgrade-from-0x` | ✅ `type: Gemini` bị từ chối lúc admission |
| 4 | `tokenPassthrough` bị cấm với provider Gemini (CEL) | `crds/kagent/ModelConfig.yaml` | ✅ cùng 3 rule CEL khác ([C](evidence/2026-11-26-c-cel.txt)) |
| 5 | *(thêm)* ModelProviderConfig "tự khám phá model" (mô tả trong CRD) | CRD `ModelProviderConfig` | ❌ **chưa có phần xử lý** ở 1.0.1: status mãi `null` ([E](evidence/2026-11-26-e-modelproviderconfig.txt)) |
| 6 | *(thêm)* Endpoint tương thích OpenAI dùng được qua provider `OpenAI` + `baseUrl` | `setup/model-providers/byo-openai` | ✅ Gemini qua `/v1beta/openai` trả lời trên harness `kagent` |
| 7 | *(thêm)* Codex bắt buộc `openAI.apiFormat: responses` | `agents/agent-harness#model-provider-support` | ✅ thiếu thì `Compatible=False`; Gemini không có `/responses` → 404 lúc chạy |

## Tài liệu tham khảo
Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)
- `setup/model-providers/about-model-providers`, `setup/model-providers/gemini`, `setup/model-providers/byo-openai`
- `agents/agent-harness#model-provider-support`, `reference/api-ref` (ModelProviderConfig)
- GitHub kagent-dev/kagent: PR #3494, #3423, #3752

## Chuẩn bị
- Lab 10 xong; cài bằng `scripts/kagent-setup.sh` (`default-model-config` = Gemini `gemini-3.5-flash-lite`)
- Port-forward controller: `kubectl -n kagent port-forward svc/kagent-controller 18090:8083`
- CLI: `kagent agent session create|invoke|delete ... --api-url http://127.0.0.1:18090 --gateway-url http://127.0.0.1:18090`

## Các bước
| Thí nghiệm | Manifest | Làm gì |
|---|---|---|
| A | [01](manifests/01-modelconfig-viet-tay.yaml), [02](manifests/02-agents.yaml) | 2 agent giống nhau, khác ModelConfig (mặc định vs viết tay `gemini-3.8-flash`) |
| B | [02](manifests/02-agents.yaml) | Đọc ActorTemplate và egress policy bằng `kubectl ate get actor-template|egress-policy -o json`; nhờ agent in env (chỉ hash) |
| C | [03](manifests/03-cel-tu-choi.yaml) | `kubectl apply --dry-run=server` 4 ModelConfig sai |
| D | [04](manifests/04-sai-luc-chay.yaml) | Secret không tồn tại, tên model sai, Gemini trên codex/claude |
| E | [05](manifests/05-modelproviderconfig.yaml), [06](manifests/06-openai-compat.yaml) | ModelProviderConfig; Gemini qua endpoint tương thích OpenAI trên harness kagent/codex |

## Kết quả

**A — ModelConfig** ([evidence](evidence/2026-11-26-a-modelconfig.txt)). Cả hai được chấp nhận và agent Ready (4,2 s và 0,16 s).
`gemini-3.5-flash-lite` trả lời ổn định; `gemini-3.8-flash` 4 lần thì 2 lần lỗi 503 "high demand", 1 lần chờ quá 300 s,
1 lần thành công sau 108 s. Runtime **không tự retry** lỗi tạm thời của provider — task thất bại ngay.

**B — Credential injection** ([evidence](evidence/2026-11-26-b-credential-injection.txt)).
- ActorTemplate chỉ có `GOOGLE_API_KEY=kagent-credential-injected`; key thật không xuất hiện ở đâu.
- Egress policy của Actor có đúng 2 đích: `kagent-controller:8083` (thay `authorization` bằng Actor JWT, audience
  `kagent-runtime`, 300 s) và `generativelanguage.googleapis.com:443` (thay `x-goog-api-key` bằng
  `ate-secret://k8s.io/default/kagent/kagent-gemini/GOOGLE_API_KEY` — tham chiếu, không phải giá trị).
- Bên trong sandbox, `GOOGLE_API_KEY` có hash trùng placeholder → agent không đọc được key thật.

**C — CEL** ([evidence](evidence/2026-11-26-c-cel.txt)): cả 4 cấu hình sai bị từ chối lúc admission với thông báo rõ ràng.

**D — Lỗi lúc reconcile và lúc chạy** ([evidence](evidence/2026-11-26-d-sai-luc-chay-va-harness.txt)).

| Trường hợp | Bị phát hiện ở | Thông báo |
|---|---|---|
| Secret không tồn tại | reconcile (trước khi chạy) | ModelConfig `ResolvedRefs=False [APIKeySecretNotFound]`; Agent `ReferenceResolutionFailed` |
| Tên model sai | **chỉ khi gọi** | Agent vẫn `Ready=True`; lượt hỏi lỗi 404 `models/gemini-khong-ton-tai is not found` |
| Gemini trên codex / claude | reconcile | `Codex/Claude does not support ModelConfig provider "Gemini"` |
| OpenAI trên codex thiếu `apiFormat` | reconcile | `Codex OpenAI requires openAI.apiFormat responses` |

**E — ModelProviderConfig** ([evidence](evidence/2026-11-26-e-modelproviderconfig.txt)).
- `type: Gemini` bị từ chối: `only OpenAI-compatible discovery is supported` (enum liệt kê 11 provider nhưng CEL chỉ cho `OpenAI`).
- `type: OpenAI` trỏ Gemini: được nhận nhưng sau 5,5 phút `status=null`, không condition, không `modelCount`, controller
  không log gì. PR #3752 (đang mở) xác nhận: *"A ModelProviderConfig can't be used today. Nothing sets its Ready condition"*.
  Bản cài đặt trước (#3423) bị đóng không merge. Mô tả CRD ("tạo ModelConfig cho model khám phá được") chưa thành hiện thực.
- Endpoint tương thích OpenAI của Gemini: `/models` 65 model, `/chat/completions` chạy, `/responses` 404.
  ModelConfig `provider: OpenAI` + `baseUrl` Gemini chạy tốt trên harness `kagent` (trả lời sau 2,1 s); trên `codex`
  qua được kiểm tra nhưng lỗi 404 khi gọi `/responses`.

## Đánh giá
Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**
- Credential không bao giờ vào Actor: kể cả agent có bash tool cũng không đọc được key (thiết kế bảo mật tốt)
- Validation mạnh: CEL chặn cấu hình mâu thuẫn ngay lúc `kubectl apply`; tham chiếu thiếu bị báo khi reconcile
- Đổi model/provider bằng một ModelConfig; endpoint tương thích OpenAI mở rộng được sang nhiều nhà cung cấp

**Nhược điểm / giới hạn**
- ModelProviderConfig có API nhưng chưa chạy (1.0.1) — phải gõ tên model bằng tay
- Tên model không được kiểm tra; lỗi chỉ lộ ra khi gọi
- Không retry lỗi tạm thời (503) — client phải tự retry; với lịch chạy tự động (UC02) đây là rủi ro
- Harness ràng buộc provider: codex/claude không dùng được Gemini, codex cần Responses API

**Tradeoff**
- Chèn credential ở gateway an toàn hơn nhưng loại bỏ các kiểu xác thực cần ký/đổi token (Vertex AI, SAP, IAM)

**Nên dùng khi / Không nên dùng khi**
- Nên: provider dùng API key tĩnh hoặc endpoint tương thích OpenAI; cần cách ly key khỏi agent
- Không nên: cần Vertex AI/SAP qua service account; cần tự động khám phá model (chờ bản có #3752)

**Điểm** (khu vực model provider)

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 5 | — | — | 4 | 3 | — | — | 3 |

- T1 = 3: ModelConfig chắc chắn, nhưng ModelProviderConfig phát hành khi chưa có phần xử lý
- T2 = 5: key không vào Actor, đã kiểm chứng từ cả cấu hình lẫn bên trong sandbox
- T5 = 4: 8 provider + endpoint tương thích OpenAI; Vertex/SAP bị loại vì không chèn header được
- T6 = 3: lỗi cấu hình rõ ràng, nhưng tên model sai và lỗi 503 chỉ lộ khi chạy
- T9 = 3: đổi provider dễ trên harness `kagent`; harness `codex`/`claude` gắn chặt provider

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Agent Ready (golden snapshot) | `kubectl wait --for=condition=Ready` | 4 | 4,2 s · 4,5 s · 0,16 s · 0,16 s (hai lần sau có vẻ dùng lại snapshot) | worker gVisor homelab |
| Một lượt hỏi `gemini-3.5-flash-lite` | CLI `invoke` | 1 | 8,6 s | |
| Lượt lỗi do tên model sai (404) | CLI `invoke` | 1 | 1,5 s | lỗi trả về nhanh |
| Một lượt hỏi qua endpoint OpenAI-compat | CLI `invoke` | 1 | 2,1 s | |
| Một lượt hỏi `gemini-3.8-flash` | CLI `invoke` | 4 | 108 s; 3 lần lỗi (503 ×2, quá 300 s) | thời điểm Google quá tải |

## Rút ra
- Ma trận: MD-01, MD-02, MD-03, MD-04, MD-05 (❌), MD-06, MD-07 (⏭️), AG-08, EG-01, RT-10
- [`docs/troubleshooting.md`](../../docs/troubleshooting.md): 503 không retry, tên model sai, ModelProviderConfig không chạy, codex + `/responses`
- [`danh-gia/ket-luan.md`](../../danh-gia/ket-luan.md): H5 ✅; thêm H13 (ModelProviderConfig chưa chạy)
- Lab 31: harness codex chạy được về cơ chế, nhưng cần provider có Responses API (OpenAI, hoặc gateway dịch được — thử ở lab 44)

## Câu hỏi mở
- Golden snapshot có được dùng chung giữa các agent cùng harness không (Ready 0,16 s)? → lab 13
- agentgateway có dịch được Responses API sang chat completions để chạy codex bằng Gemini không? → lab 44
- Memory dùng embedding Gemini cùng hostname với model chat: có xung đột "hai credential cùng hostname + header" không? → lab 26

## Dọn dẹp
```bash
kubectl delete -f labs/11-modelconfig/manifests/ --ignore-not-found
```
