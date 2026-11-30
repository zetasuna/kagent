# Lab 11 — ModelConfig và ModelProviderConfig

> Trạng thái: ✅ xong (trừ prompt caching — không có key Anthropic) · Ngày: 2026-11-26 (chạy lại theo đúng các lệnh dưới đây 2026-11-29: lần 2, lần 3, vòng kiểm 1–3) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 (2 lần đầu: 1.0.1) · Harness: `kagent` (+ `codex`, `claude` để thử ràng buộc) · Model: Gemini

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

- Lab 10 xong: kagent đã cài bằng `scripts/kagent-setup.sh`, `./scripts/kagent-verify.sh` ra `FAIL: 0` (`default-model-config` = Gemini `gemini-3.5-flash-lite`). Chỉ cần key Gemini.
- **Terminal 1** — port-forward cố định tới controller, để chạy suốt lab. CLI vẫn chạy khi thiếu nó (cổng 8083 trống thì CLI tự mở `kubectl port-forward` tạm cho từng lệnh — `get-started/your-first-agent`), nhưng port-forward cố định giúp mỗi lệnh nhanh hơn và số đo thời gian không lẫn thời gian mở port-forward:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
  Terminal này in nhiều dòng `E… portforward.go… Error copying from remote stream to local connection … broken pipe` — vô hại (CLI/grpcurl đóng kết nối sớm, lệnh vẫn chạy đúng). Chỉ chạy lại khi lệnh port-forward đã **thoát** về dấu nhắc.

- **Terminal 2** — mọi lệnh bên dưới chạy ở đây, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/11-modelconfig/manifests
  # Xoá Session — thử lại vì ngay sau một lượt, Session còn bận suspend/checkpoint
  # (lỗi "session has an active checkpoint or idle lifecycle operation", kể cả với --force)
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent một câu trong Session mới, rồi xoá Session
  ask() { local sid; sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); kagent agent invoke --session "$sid" --task "$2"; del "$sid"; }
  ```

## Các bước

Chạy **theo đúng thứ tự** — bước sau dùng tài nguyên của bước trước (02 cần ModelConfig ở 01; 04 dùng template `lab11-lite` ở 02).

### A — ModelConfig mặc định và viết tay

```bash
kubectl apply -f $M/01-modelconfig-viet-tay.yaml        # ModelConfig lab11-gemini-flash (gemini-3.5-flash) — PHẢI trước 02
kubectl apply -f $M/02-agents.yaml                      # 2 agent: lab11-lite (mặc định), lab11-flash (viết tay)
kubectl -n kagent get modelconfigs.api.kagent.dev       # 2 dòng, đều provider Gemini
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab11-lite agents.api.kagent.dev/lab11-flash --timeout=300s
ask lab11-lite  "In one sentence: what does a Kubernetes ReplicaSet do?"
ask lab11-flash "In one sentence: what does a Kubernetes ReplicaSet do?"
```

Mong đợi: hai agent `condition met`; mỗi agent trả lời một câu (`lab11-lite`: model mặc định `gemini-3.5-flash-lite`; `lab11-flash`: `gemini-3.5-flash` của ModelConfig viết tay). Thời gian tuỳ tải của Google: vài giây tới vài phút (`gemini-3.5-flash` đo được 4–144 s; runtime chỉ gửi **một** request, không tự thử lại). Nếu gặp `Error 503 … high demand`, hoặc lệnh treo tới 5 phút rồi `Error: invoke Session: context deadline exceeded` (Google quá tải — từng gặp liên tục với `gemini-3.8-flash`), chạy lại lệnh `ask`: runtime không tự thử lại.

### B — API key không vào Actor

```bash
# 1. Cấu hình runtime: biến môi trường trong ActorTemplate của lab11-lite
T=$(kubectl ate get actor-template --atespace kagent | awk '$2 ~ /^lab11-lite-/ {print $2; exit}')
kubectl ate get actor-template "$T" --atespace kagent -o json | jq -r '.. | objects | select(.name? == "GOOGLE_API_KEY") | .value'
# 2. Egress policy của Actor: đích được phép và header được chèn
SID=$(kagent agent session create --agent lab11-lite -o json | jq -r '.session.id')
kubectl ate get egress-policy "session-$SID" --atespace kagent -o json \
  | jq -r '.rules[] | (.http // .https) | "\(.hostnames | join(",")) -> \([.effects.replaceHeaders[]? | .header + " <- " + (.credentialUri // "actorJwt")] | join("; "))"'
# 3. Bên trong sandbox: nhờ agent in 12 ký tự đầu của biến (đủ phân biệt, không lộ cả key nếu có)
kagent agent invoke --session "$SID" --task "Run this exact shell command with your bash tool and return only its raw output: printenv GOOGLE_API_KEY | head -c 12"
del "$SID"
```

Mong đợi: (1) `kagent-credential-injected`; (2) đúng 2 dòng — `kagent-controller…` ← `actorJwt` và `generativelanguage.googleapis.com -> x-goog-api-key <- ate-secret://…/kagent-gemini/GOOGLE_API_KEY`; (3) `kagent-crede` (đầu của placeholder), **không phải** `AIza…`. `kubectl ate` in thêm `Warning: no --token-file given; acting as the shared identity …` — vô hại.

### C — Ràng buộc CEL (không tạo gì)

```bash
kubectl apply --dry-run=server -f $M/03-cel-tu-choi.yaml
```

Mong đợi: 4 dòng `is invalid` — `tokenPassthrough must be false…`, `provider.openAI must be nil…`, `apiKeySecret must be set…`, `at most one of the fields in [actorJwt apiKeySecret tokenPassthrough]…`.

### D — Sai lúc reconcile, lúc chạy, và harness không hợp

```bash
kubectl apply -f $M/04-sai-luc-chay.yaml
sleep 20
kubectl -n kagent get agents.api.kagent.dev
for a in lab11-secret-khong-co lab11-gemini-tren-codex lab11-gemini-tren-claude; do
  echo "== $a"; kubectl -n kagent get agents.api.kagent.dev $a -o jsonpath='{range .status.conditions[?(@.status=="False")]}{.type}: {.message}{"\n"}{end}'
done
ask lab11-model-khong-co "Say hi"
```

Mong đợi: 3 agent `READY=False` — `secret secret-khong-ton-tai not found`; `Codex does not support ModelConfig provider "Gemini"`; `Claude does not support…`. `lab11-model-khong-co` lại `READY=True`, chỉ khi hỏi mới lỗi `404 … models/gemini-khong-ton-tai is not found`.

### E — ModelProviderConfig và endpoint tương thích OpenAI

```bash
sed 's/type: OpenAI/type: Gemini/' $M/05-modelproviderconfig.yaml | kubectl apply --dry-run=server -f -
kubectl apply -f $M/05-modelproviderconfig.yaml
sleep 60
kubectl -n kagent get modelproviderconfigs.api.kagent.dev
kubectl apply -f $M/06-openai-compat.yaml
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab11-openai-compat agents.api.kagent.dev/lab11-openai-responses-codex --timeout=300s
kubectl -n kagent get agents.api.kagent.dev lab11-openai-compat-codex -o jsonpath='{.status.conditions[?(@.type=="Compatible")].message}{"\n"}'
ask lab11-openai-compat "Reply with exactly: pong"
ask lab11-openai-responses-codex "Reply with exactly: pong"
```

Mong đợi: `type: Gemini` bị từ chối (`only OpenAI-compatible discovery is supported`); ModelProviderConfig có cột `MODELS`, `READY` **trống** (chưa có phần xử lý ở 1.0.1); `Codex OpenAI requires openAI.apiFormat responses`; `lab11-openai-compat` trả lời `pong`; agent codex lỗi `404 … /v1beta/openai/responses`.

## Kết quả

**Vòng kiểm 1 — 2026-11-29**: trình chạy trích **nguyên văn mọi khối lệnh** của README, chạy tuần tự trong `zsh -i` với rc của máy này (noclobber, extendedglob, `cat`=`bat`), port-forward chạy nền — [evidence](evidence/2026-11-29-vong1.log). A–E và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào: 2 agent Ready sau 3,0 s; `lab11-flash` lại 503 (sau 129 s); key không vào Actor; endpoint tương thích OpenAI trả `pong` sau 3,7 s.

**Vòng kiểm 2 — 2026-11-29** (xác nhận, cả chuỗi lab 10 → 14 từ cluster trống) — [evidence](evidence/2026-11-29-vong2.log): B–E và Dọn dẹp khớp; riêng A: `ask lab11-flash` treo đúng 300 s rồi `Error: invoke Session: context deadline exceeded` — Mong đợi chỉ ghi 503. Gọi thẳng API: `gemini-3.8-flash` 3/3 lần quá 40 s, `gemini-3.7-flash` 2 lần quá 40 s + 1 lần 503, `gemini-3.5-flash` 3/3 lần HTTP 200 trong 1,2–1,8 s → đổi ModelConfig viết tay sang `gemini-3.5-flash`, ghi cả hai kiểu lỗi vào Mong đợi.

**Vòng kiểm 3 — 2026-11-29** (chỉ lab 11, sau khi đổi model) — [evidence](evidence/2026-11-29-vong3.log): A–E và Dọn dẹp khớp Mong đợi, **không phải sửa gì**: 2 agent Ready sau 7,8 s; `lab11-lite` trả lời sau 1,6 s, `lab11-flash` (`gemini-3.5-flash`) sau 4,2 s.

**Vòng kiểm 4 — 2026-11-30** (chuỗi xác nhận lab 10 → 14, chạy bằng [`scripts/lab-check.py`](../../scripts/lab-check.py)) — [evidence](evidence/2026-11-30-vong4.log): A–E và Dọn dẹp khớp Mong đợi; `lab11-flash` trả lời đúng nhưng sau **85,6 s** (API Gemini chậm — không lỗi; ghi thêm vào Mong đợi), `lab11-lite` 3,4 s.

**Vòng kiểm 5 — 2026-11-30** (vòng cuối của chuỗi xác nhận 10 → 14, `scripts/lab-check.py`) — [evidence](evidence/2026-11-30-vong5.log): A–E và Dọn dẹp khớp Mong đợi, không phải sửa lệnh nào; `lab11-flash` trả lời đúng sau **143,9 s**. Log egress: chỉ **1** request tới `gemini-3.5-flash` (Google giữ luồng trả lời lâu — gọi thẳng API lúc đó cũng 503), tức runtime `kagent` **không** retry; còn harness `codex` gửi **6** request tới `/responses` cho một lượt 404 (codex tự thử lại 5 lần).

> **Chạy lại lần 3 — 2026-11-29, trên Substrate 1.0.0** (sau khi script đổi khỏi 1.0.1, xem lab 10) — lệnh nguyên văn, [evidence](evidence/2026-11-29-r3-chay-lai.txt): A–E cho **cùng kết quả**; `lab11-flash` lại 503 ở lượt đầu, lượt sau trả lời; dọn dẹp sạch (không còn agent, không còn Session).
>
> **Chạy lại 2026-11-29** theo đúng các lệnh ở mục "Các bước" ([evidence](evidence/2026-11-29-chay-lai.txt)): A–E cho cùng kết quả. Phát hiện thêm: **xoá Session ngay sau một lượt bị từ chối kể cả với `--force`** (`session has an active checkpoint or idle lifecycle operation: resource conflict`) → Session bị sót nếu không thử lại; hàm `del` ở mục Chuẩn bị xử lý việc này. `gemini-3.8-flash` lại lỗi 503 ở lượt đầu, lượt sau thì trả lời.

**A — ModelConfig** ([evidence](evidence/2026-11-26-a-modelconfig.txt)). Cả hai được chấp nhận và agent Ready (4,2 s và 0,16 s). `gemini-3.5-flash-lite` trả lời ổn định; `gemini-3.8-flash` 4 lần thì 2 lần lỗi 503 "high demand", 1 lần chờ quá 300 s, 1 lần thành công sau 108 s. Runtime **không tự retry** lỗi tạm thời của provider — task thất bại ngay.

**B — Credential injection** ([evidence](evidence/2026-11-26-b-credential-injection.txt)).

- ActorTemplate chỉ có `GOOGLE_API_KEY=kagent-credential-injected`; key thật không xuất hiện ở đâu.
- Egress policy của Actor có đúng 2 đích: `kagent-controller:8083` (thay `authorization` bằng Actor JWT, audience `kagent-runtime`, 300 s) và `generativelanguage.googleapis.com:443` (thay `x-goog-api-key` bằng `ate-secret://k8s.io/default/kagent/kagent-gemini/GOOGLE_API_KEY` — tham chiếu, không phải giá trị).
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
- `type: OpenAI` trỏ Gemini: được nhận nhưng sau 5,5 phút `status=null`, không condition, không `modelCount`, controller không log gì. PR #3752 (đang mở) xác nhận: *"A ModelProviderConfig can't be used today. Nothing sets its Ready condition"*. Bản cài đặt trước (#3423) bị đóng không merge. Mô tả CRD ("tạo ModelConfig cho model khám phá được") chưa thành hiện thực.
- Endpoint tương thích OpenAI của Gemini: `/models` 65 model, `/chat/completions` chạy, `/responses` 404. ModelConfig `provider: OpenAI` + `baseUrl` Gemini chạy tốt trên harness `kagent` (trả lời sau 2,1 s); trên `codex` qua được kiểm tra nhưng lỗi 404 khi gọi `/responses`.

## Lỗi gặp khi chạy và cách sửa

Mọi lỗi gặp khi làm theo README, kể cả lỗi của người chạy, kèm cách đã xử lý. Loại: **hướng dẫn** (README sai/thiếu) · **script** · **sản phẩm** (kagent/docs) · **môi trường** (cluster, shell, provider) · **người chạy**.

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| 26/11 | A | `ask lab11-flash`: `Error 503 … high demand`; có lần chờ quá 300 s | Google quá tải `gemini-3.8-flash`; runtime không tự thử lại | Mong đợi ghi rõ, chạy lại `ask` (gặp lại ở lần 2, lần 3, vòng kiểm 1 — 503 sau 129 s) | môi trường (provider) · sản phẩm (không retry) |
| 29/11 lần 2 | A–E (`ask`) | xoá Session ngay sau một lượt: `session has an active checkpoint or idle lifecycle operation: resource conflict`, kể cả `--force` → Session bị sót | Session còn bận suspend/checkpoint sau lượt hỏi | thêm hàm `del` (thử lại 5 lần, cách 2 s); `ask` dùng `del` | sản phẩm · hướng dẫn |
| vòng kiểm 1 | Terminal 1 | 34 dòng `E… Error copying from remote stream to local connection … broken pipe` | client (CLI, grpcurl) đóng kết nối sớm — vô hại, lệnh vẫn chạy đúng | ghi chú dưới khối Terminal 1: chỉ chạy lại khi port-forward đã thoát | hướng dẫn (thiếu giải thích) |
| vòng kiểm 2 | A | `ask lab11-flash` treo 300 s rồi `Error: invoke Session: context deadline exceeded` (Mong đợi chỉ ghi 503) | `gemini-3.8-flash` quá tải gần như mọi lần (gọi thẳng API: 3/3 lần quá 40 s); CLI hết `--timeout` mặc định 5 phút | đổi ModelConfig viết tay sang `gemini-3.5-flash` (3/3 lần trả lời dưới 2 s); Mong đợi ghi cả 503 lẫn treo 5 phút | môi trường (provider) · hướng dẫn |
| vòng kiểm 2 | Terminal 1 | README ngụ ý lệnh `kagent` cần port-forward ở Terminal 1 | CLI tự mở `kubectl port-forward` tạm khi cổng 8083 trống (docs `get-started/your-first-agent`) | sửa lời giải thích: port-forward cố định để nhanh và để số đo không lẫn thời gian mở port-forward | hướng dẫn (giải thích) |
| vòng kiểm 3 | — | không gặp lỗi (lệnh thoát khác 0 chỉ ở C và E — README đã báo trước) | | | |
| vòng kiểm 4 (30/11) | A | không lỗi — `lab11-flash` trả lời sau 85,6 s | API Gemini chậm nhất thời | ghi vào Mong đợi: thường vài giây, có lúc hơn 1 phút | — (ghi chú) |
| vòng kiểm 5 (30/11) | A | không lỗi — `lab11-flash` trả lời sau 143,9 s | Google quá tải `gemini-3.5-flash` (gọi thẳng: 503); runtime gửi 1 request, không retry | ghi khoảng đo được vào Mong đợi: 4–144 s | — (ghi chú) |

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
| Agent Ready (golden snapshot) | `kubectl wait --for=condition=Ready` | 5 | 4,2 s · 4,5 s · 0,16 s · 0,16 s (hai lần 0,16 s đo **sau khi** đã chờ một agent khác tạo cùng lúc — agent này được dựng song song trong lúc chờ, nên không chứng tỏ dùng lại snapshot; lab 13 đo riêng); 29/11: 2 agent cùng chờ 10,8 s | worker gVisor homelab |
| Một lượt hỏi `gemini-3.5-flash-lite` | CLI `invoke` | 1 | 8,6 s | |
| Lượt lỗi do tên model sai (404) | CLI `invoke` | 1 | 1,5 s | lỗi trả về nhanh |
| Một lượt hỏi qua endpoint OpenAI-compat | CLI `invoke` | 1 | 2,1 s | |
| Một lượt hỏi `gemini-3.8-flash` | CLI `invoke`/`ask` | 10 | 3 lần trả lời (108 s; 2 lần ngày 29/11 không đo); 7 lần lỗi (503 ×5 — có lần sau 129 s; treo 300 s rồi `context deadline exceeded` ×2) | Google quá tải 26–29/11 → bỏ model này từ vòng kiểm 3 |
| Một lượt hỏi `gemini-3.5-flash` | CLI `ask` (gồm tạo + xoá Session) | 3 | 4,2 s · 85,6 s · 143,9 s | thay `gemini-3.8-flash` từ vòng kiểm 3; 2 lần sau: Google chậm (1 request, không retry), vẫn trả lời |

## Rút ra

- Ma trận: MD-01, MD-02, MD-03, MD-04, MD-05 (❌), MD-06, MD-07 (⏭️), AG-08, EG-01, RT-10
- [`docs/troubleshooting.md`](../../docs/troubleshooting.md): 503 không retry, tên model sai, ModelProviderConfig không chạy, codex + `/responses`
- [`danh-gia/ket-luan.md`](../../danh-gia/ket-luan.md): H5 ✅; thêm H13 (ModelProviderConfig chưa chạy)
- Xoá Session ngay sau lượt hỏi cần thử lại (Session còn bận suspend/checkpoint) → ghi vào troubleshooting, ma trận SE-01
- Lab 31: harness codex chạy được về cơ chế, nhưng cần provider có Responses API (OpenAI, hoặc gateway dịch được — thử ở lab 44)

## Câu hỏi mở

- Ready 0,16 s của agent thứ hai: dựng song song hay dùng lại snapshot? (khả năng cao là song song) → lab 13 đo thời gian dựng một revision khi đứng riêng
- agentgateway có dịch được Responses API sang chat completions để chạy codex bằng Gemini không? → lab 44
- Memory dùng embedding Gemini cùng hostname với model chat: có xung đột "hai credential cùng hostname + header" không? → lab 26

## Dọn dẹp

```bash
kubectl delete -f $M/ --ignore-not-found     # xoá mọi agent, template, ModelConfig, ModelProviderConfig của lab
kubectl -n kagent get agents.api.kagent.dev   # mong đợi: No resources found
# Đóng port-forward ở terminal 1 (Ctrl-C)
```
