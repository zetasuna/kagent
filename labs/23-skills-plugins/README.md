# Lab 23 — Skills và plugins

> Trạng thái: ✅ xong · Ngày: 2026-11-30 (2 vòng) · Phiên bản: kagent 1.0.1 / Substrate 1.0.0 · Harness: `kagent` · Model: Gemini

## Mục tiêu

- Build skill `release-notes` (ví dụ của docs), đẩy lên registry OCI, pin digest, gắn vào agent
- Ra phiên bản mới của skill: revision mới, Session cũ giữ nội dung cũ
- Đóng gói thành plugin; allowlist skill; plugin định dạng Claude; giới hạn 10.000 entry
- Các lỗi nguồn: API chặn gì, controller chặn gì, cái gì chỉ hỏng khi agent khởi động (digest sai, nguồn `git`, 30 image)

## Tính năng được phủ

ID trong [`danh-gia/ma-tran-tinh-nang.md`](../../danh-gia/ma-tran-tinh-nang.md): `TL-08`, `TL-09` · Use case: UC03

## Nhận định cần kiểm chứng

Sau lab, đổi mức bằng chứng: 📄 → ✅ hoặc ❌ (và cập nhật ma trận).

| # | Nhận định | Nguồn | Bước | Kết quả |
|---|---|---|:---:|:---:|
| 1 | Nguồn OCI phải pin digest, tag bị từ chối; `git` cần commit đầy đủ; mỗi nguồn đúng một loại; tên skill không trùng | `_assets/snippets/artifact-sources.md`, `skills-and-mcp/skills#naming-rules` | B | ✅ 4 manifest sai đều bị API từ chối (tag, commit ngắn, hai nguồn, trùng tên) |
| 2 | Agent có skill dùng `list_skills`/`load_skill` rồi `bash` chạy script của skill | `examples/skills#skill-tools-and-built-in-tools` | C | ✅ release notes đúng 3 mục; tool có `list_skills`, `load_skill`, `load_skill_resource` + 7 built-in |
| 3 | **Docs mâu thuẫn**: image OCI "mounted as a read-only volume", nhưng "file tools … read and write anywhere in the sandbox, including `/skills`" | `artifact-sources.md`, `examples/skills` (IMPORTANT) | C | ✅ phân xử: `/skills/release-notes` **ghi được** (`touch` → `GHI-DUOC`) — câu "read-only volume" sai với runtime kagent |
| 4 | Sửa skill = digest mới → revision mới; Session cũ giữ nội dung skill cũ | `examples/skills#publish-a-new-version-of-the-skill` | D | ✅ revision mới sau ~8 s; Session cũ ra bản cũ, Session mới ra `(v2)` |
| 5 | Plugin chỉ bật skill có trong allowlist; danh sách rỗng được chấp nhận và agent không có skill nào | `skills-and-mcp/plugins#skill-allowlist` | E | ✅ plugin chạy; allowlist rỗng → Ready, agent trả `NONE` |
| 6 | Plugin định dạng Claude trên Harness kagent → agent không khởi động (`plugin is Claude-format; …`) | `skills-and-mcp/plugins#claude-format-plugins` | F | ✅ log `plugin is Claude-format; only the Agent Plugins format … is supported here`; `latest` trống |
| 7 | Plugin hơn 10.000 entry bị từ chối | `skills-and-mcp/plugins#plugin-limits` | F | ✅ `artifact contains more than 10000 filesystem entries` |
| 8 | Digest sai vẫn biên dịch; agent `Ready=False [ActorTemplatePending]`, lỗi chỉ có trong log worker (`materialize`) | `examples/skills#troubleshoot-a-skill-that-does-not-load` | F | ✅ có `desired`, `latest` trống; lý do nằm ngay trong Ready message: `could not pull image …@sha256:0000…` (không cần đọc log worker) |
| 9 | Nguồn `git` làm agent kẹt `GoldenActorCrashed` ở 1.0.1 (kagent#3435 chưa merge) | `artifact-sources.md` (WARNING) | F | ✅ `fatal: unable to access 'https://github.com/…': Could not resolve host` — sandbox không có egress tới github |
| 10 | Tên skill có `/` bị từ chối trước khi fetch — API **không** chặn (dry-run lúc soạn), xem controller có chặn không | `skills-and-mcp/skills#naming-rules` | G | ❌ controller cũng **không** chặn: dựng revision, chỉ hỏng khi kéo image |
| 11 | Tối đa 29 image OCI/Actor; quá thì lỗi `runtime revision has <n> volumes …` khi dựng ActorTemplate | `artifact-sources.md` | G | ✅ `runtime revision has 33 volumes and 33 container mounts; Substrate supports at most 32…` — `Compatible=False [ActorTemplateInvalid]` |

## Tài liệu tham khảo

Đường dẫn trong `upstream/1.0.1/docs/` — link: [`docs-index.md`](../../upstream/1.0.1/docs-index.md)

- `examples/skills` (ví dụ chính), `skills-and-mcp/skills`, `skills-and-mcp/plugins`, `_assets/snippets/artifact-sources.md`

## Chuẩn bị

- kagent đã cài, `./scripts/kagent-verify.sh` ra `FAIL: 0`. Chỉ cần key Gemini.
- `podman` trên máy (đã có). Không cần docker.
- **Registry: [ttl.sh](https://ttl.sh)** — registry công khai, ẩn danh, HTTPS, image tự xoá sau tối đa 24 giờ. Không cần tài khoản; worker kéo được qua Internet. Lưu ý: ai biết tên repo đều kéo được image — chỉ đẩy nội dung của lab này. Muốn dùng ghcr.io thì package phải để public (worker kéo bằng credential của nó, không dùng `imagePullSecrets`).
- Mã nguồn có sẵn trong repo: [`src/release-notes/`](src/release-notes/) (skill), [`src/plugin-release-tools/`](src/plugin-release-tools/) (manifest plugin), [`src/plugin-claude/`](src/plugin-claude/) (manifest định dạng Claude), [`src/Containerfile`](src/Containerfile) (`FROM scratch`). Khi soạn lab, cả 5 image đã build thử bằng podman trên máy (không đẩy đi đâu); script `group.sh` cho ra đúng output của docs.
- **Terminal 1** — để chạy suốt lab:
  ```bash
  kubectl -n kagent port-forward svc/kagent-controller 8083:8083
  ```
- **Terminal 2** — mọi lệnh bên dưới, từ thư mục gốc repo:
  ```bash
  cd ~/kagent
  M=labs/23-skills-plugins/manifests
  S=labs/23-skills-plugins/src
  B=.runs/lab23                                              # thư mục build, đã nằm trong .gitignore
  ms() { date +%s%3N; }
  cond() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{range .status.conditions[*]}{.type}={.status} [{.reason}] {.message}{"\n"}{end}'; }
  rev() { kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='desired={.status.desiredRevision} latest={.status.latestSuccessfulRevision}{"\n"}'; }
  del() { for i in 1 2 3 4 5; do kagent agent session delete "$1" --force >/dev/null 2>&1 && return 0; sleep 2; done; echo "khong xoa duoc session $1"; }
  # Hỏi agent trong Session mới rồi xoá Session. Gặp 429 (key free tier: 15 request/phút, agent dùng tool gọi model nhiều lần
  # mỗi lượt) hoặc 503 (Google quá tải) thì chờ 60 s (hết một cửa sổ quota) rồi hỏi lại, tối đa 4 lần
  ask() { local sid out i; for i in 1 2 3 4; do sid=$(kagent agent session create --agent "$1" -o json | jq -r '.session.id'); out=$(kagent agent invoke --session "$sid" --task "$2" 2>&1); del "$sid"; printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  moi() { kagent agent session create --agent "$1" -o json | jq -r '.session.id'; }
  # noi $S "cau hoi": hỏi tiếp trong Session có sẵn; gặp 429/503 thì chờ 60 s rồi hỏi lại (tối đa 4 lần)
  noi() { local out i; for i in 1 2 3 4; do out=$(kagent agent invoke --session "$1" --task "$2" 2>&1); printf '%s\n' "$out"; printf '%s' "$out" | grep -q -E 'Error (429|503)' || return 0; echo "(Gemini 429/503 - cho 60 s roi hoi lai)"; sleep 60; done; }
  # Build thư mục $B/<ten> thành image, đẩy lên ttl.sh, in tham chiếu đã pin digest
  day() { podman build -q --platform linux/amd64 -f $S/Containerfile -t "$REPO-$1:24h" "$B/$1" >/dev/null && podman push -q --digestfile "$B/$1.digest" "$REPO-$1:24h" && echo "$REPO-$1@$(cat "$B/$1.digest")"; }
  # Log worker liên quan tới việc tải skill/plugin của một agent
  log_skill() { kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers --tail=5000 2>/dev/null | grep -- "$1" | grep -o -E '"(message|msg|error)":"[^"]*"' | grep -i -E 'materializ|plugin|pull|fatal|entries|resolve' | sort -u | tail -3 | cut -c1-300; }
  # Chờ condition Ready báo golden build thất bại (tối đa 3 phút) rồi in message: cho_loi <agent>
  cho_loi() { local t=$(ms) m; until m=$(kubectl -n kagent get agents.api.kagent.dev "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}'); [[ "$m" == *"golden build failed"* ]]; do sleep 5; [ $(( $(ms) - t )) -gt 180000 ] && break; done; echo "Ready: $m"; }
  CAU="Turn these commit subjects into release notes. feat: add checkpoint API. fix: correct revision digest. docs: update install guide."
  ```

## Các bước

Chạy **theo thứ tự**: các bước sau dùng biến digest của bước A. Mở terminal mới thì chạy lại khối helper và `source $B/env`.

### A — Build và đẩy 5 image

```bash
rm -rf $B && mkdir -p $B
cp -r $S/release-notes $B/skill
cp -r $S/release-notes $B/skill-v2 && sed -i 's/### %s/### %s (v2)/' $B/skill-v2/scripts/group.sh
mkdir -p $B/plugin/skills && cp $S/plugin-release-tools/plugin.json $B/plugin/ && cp -r $S/release-notes $B/plugin/skills/
mkdir -p $B/claude/skills && cp -r $S/plugin-claude/.claude-plugin $B/claude/ && cp -r $S/release-notes $B/claude/skills/
mkdir -p $B/lon/skills/rac && cp $S/plugin-release-tools/plugin.json $B/lon/ && cp -r $S/release-notes $B/lon/skills/ && (cd $B/lon/skills/rac && seq -f 'f%05g' 1 10001 | xargs touch)
find $B/lon -mindepth 1 | wc -l
export REPO=ttl.sh/kagent-lab23-$(uuidgen | cut -c1-8)
export SKILL_OCI=$(day skill) SKILL_V2_OCI=$(day skill-v2) PLUGIN_OCI=$(day plugin) CLAUDE_OCI=$(day claude) LON_OCI=$(day lon)
printf 'export REPO=%s SKILL_OCI=%s SKILL_V2_OCI=%s PLUGIN_OCI=%s CLAUDE_OCI=%s LON_OCI=%s\n' "$REPO" "$SKILL_OCI" "$SKILL_V2_OCI" "$PLUGIN_OCI" "$CLAUDE_OCI" "$LON_OCI" >| $B/env
cat $B/env | tr ' ' '\n'
```

Mong đợi: `10008` entry trong plugin `lon`; 5 tham chiếu dạng `ttl.sh/kagent-lab23-xxxxxxxx-<ten>@sha256:<64 hex>` (mỗi image vài KB, riêng `lon` lâu hơn một chút).

### B — API chặn nguồn sai

```bash
kubectl apply --dry-run=server -f $M/04-api-tu-choi.yaml
```

Mong đợi (nhận định 1): cả 4 bị từ chối — `source.oci … should match '^[^[:space:]@]+@sha256:[0-9a-f]{64}$'` (tag), `source.git.commit … should match '^([0-9a-fA-F]{40}|[0-9a-fA-F]{64})$'` (commit ngắn), `exactly one of the fields in [oci git bucket] must be set`, `spec.skills[1]: Duplicate value: {"name":"release-notes"}`.

### C — Skill OCI

```bash
envsubst '$SKILL_OCI' < $M/01-skill.yaml | kubectl apply -f -
t=$(ms); kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab23-writer --timeout=300s; echo "Ready sau $(( $(ms) - t )) ms"
rev lab23-writer
S1=$(moi lab23-writer); echo "S1=$S1"
noi $S1 "$CAU"
noi $S1 "What skills do you have? Then list the exact names of every tool you can call, one per line."
noi $S1 "Use your bash tool to run exactly: ls -la /skills/release-notes; touch /skills/release-notes/thu 2>&1 && echo GHI-DUOC || echo CHI-DOC . Return the raw output."
```

Mong đợi (nhận định 2, 3):

- `Ready` (lần đầu gồm cả kéo image skill); `desired` = `latest`
- Release notes đúng 3 mục `### Added / ### Fixed / ### Changed` như output của script
- Có skill `release-notes`; tool có `list_skills`, `load_skill`, `load_skill_resource` cùng 7 built-in tool
- `/skills/release-notes` có `SKILL.md`, `scripts/`; ghi lại `GHI-DUOC` hay `CHI-DOC` → nhận định 3 nghiêng về câu nào

Giữ `S1` cho bước D.

### D — Phiên bản mới của skill

```bash
R1=$(kubectl -n kagent get agents.api.kagent.dev lab23-writer -o jsonpath='{.status.latestSuccessfulRevision}')
envsubst '$SKILL_OCI' < $M/01-skill.yaml | sed "s|$SKILL_OCI|$SKILL_V2_OCI|" | kubectl apply -f -
t=$(ms); sleep 2; until [ "$(rev lab23-writer | awk '{print $1}' | cut -d= -f2)" = "$(rev lab23-writer | awk '{print $2}' | cut -d= -f2)" ]; do sleep 2; done; echo "revision moi san sang sau $(( $(ms) - t )) ms"
rev lab23-writer; echo "cu: $R1"
noi $S1 "$CAU"
S2=$(moi lab23-writer); noi $S2 "$CAU"
del $S1; del $S2
```

Mong đợi (nhận định 4): revision mới khác `R1`; `S1` (Session cũ) vẫn ra `### Added` **không** có `(v2)`; `S2` ra `### Added (v2)`.

### E — Plugin và allowlist

```bash
envsubst '$PLUGIN_OCI' < $M/02-plugin.yaml | kubectl apply -f -
kubectl -n kagent wait --for=condition=Ready agents.api.kagent.dev/lab23-plugin agents.api.kagent.dev/lab23-plugin-rong --timeout=300s
ask lab23-plugin "$CAU"
ask lab23-plugin-rong "What skills do you have? Answer with skill names only, or NONE."
cond lab23-plugin-rong
```

Mong đợi (nhận định 5): `lab23-plugin` ra release notes như bước C; `lab23-plugin-rong` **Ready**, không lỗi, trả lời `NONE` (không có skill nào).

### F — Lỗi chỉ lộ ra khi agent khởi động

```bash
envsubst '$CLAUDE_OCI $LON_OCI $REPO' < $M/03-loi-luc-chay.yaml | kubectl apply -f -
for a in lab23-claude-format lab23-qua-lon lab23-sai-digest lab23-git; do echo "== $a"; cho_loi $a; rev $a; log_skill $a; done
```

Mong đợi — cả 4 được API nhận, có `desired` nhưng **`latest` trống** (golden snapshot dựng thất bại); Ready message `golden build failed (GoldenActorCrashed)…` — controller tự thử lại nên reason đổi qua lại `ActorTemplateRetrying` / `ActorTemplatePending` (`cho_loi` chờ tới khi thấy câu thất bại):

- `lab23-claude-format` (nhận định 6): log có `plugin is Claude-format; only the Agent Plugins format (plugin.json at the plugin root) is supported here`
- `lab23-qua-lon` (nhận định 7): log có `artifact contains more than 10000 filesystem entries`
- `lab23-sai-digest` (nhận định 8): Ready message có `could not pull image …@sha256:0000…`
- `lab23-git` (nhận định 9): log có `fatal: unable to access …` (`Could not resolve host`)

Ghi lại `reason` thật của từng agent — docs không nói rõ 3 trường hợp đầu báo reason gì. Nếu `log_skill` trống, xem toàn bộ: `kubectl -n kagent logs -l ate.dev/worker-pool=kagent-default --all-containers --tail=300 | grep -i error | tail`.

### G — Lỗi controller bắt lúc biên dịch

```bash
kubectl apply -f $M/05-loi-bien-dich.yaml
sleep 20
for a in lab23-ten-xuyet lab23-30-image; do echo "== $a"; rev $a; cond $a; done
```

Mong đợi (nhận định 10, 11) — digest trong file này là giả, nên nếu agent qua được biên dịch thì sẽ hỏng ở bước kéo image:

- `lab23-ten-xuyet`: controller **không** kiểm tên `release/notes` — có `desired`, chỉ hỏng khi kéo image giả: Ready message `golden build failed (GoldenActorCrashed): could not pull image ttl.sh/kagent-lab23-gia/skill@sha256:0000…` (đã thấy ở vòng 1)
- `lab23-30-image`: `runtime revision has 33 volumes and … container mounts; Substrate supports at most 32 volumes and 32 mounts per container` (30 image + 3 volume của kagent)

## Kết quả

Chạy 2026-11-30 bằng [`scripts/lab-check.py`](../../scripts/lab-check.py) — evidence: [vòng 1](evidence/2026-11-30-vong1.log), [vòng 2](evidence/2026-11-30-vong2.log). Image đẩy lên `ttl.sh` (công khai, tự xoá sau 24 giờ) chỉ chứa skill mẫu và manifest plugin.

| Bước | Thấy gì (vòng 2) | Khớp mong đợi? |
|---|---|:---:|
| A | 10008 entry trong `lon`; 5 tham chiếu `ttl.sh/kagent-lab23-…@sha256:…` (đẩy mất ~41 s) | ✅ |
| B | 4 lỗi `is invalid` đúng 4 luật | ✅ |
| C | Ready ~12 s (gồm kéo image); release notes 3 mục; có 3 tool skill + 7 built-in; `/skills/release-notes` ghi được | ✅ |
| D | revision mới sau ~8 s; Session cũ bản cũ, Session mới `(v2)` | ✅ |
| E | plugin ra release notes; plugin allowlist rỗng → `NONE`, vẫn Ready | ✅ |
| F | cả 4: `latest` trống, `golden build failed (GoldenActorCrashed)`; message đúng từng trường hợp (Claude-format, >10000 entry, `could not pull image`, `Could not resolve host`) | ✅ (vòng 2) |
| G | `lab23-ten-xuyet`: tên có `/` qua được, hỏng khi kéo image giả; `lab23-30-image`: 33 volume → `ActorTemplateInvalid` | ✅ |

## Lỗi gặp khi chạy và cách sửa

| Lần | Bước | Lỗi / triệu chứng | Nguyên nhân | Cách sửa | Loại |
|---|---|---|---|---|---|
| vòng 1 | E | `ask lab23-plugin` dính 429 một lần | quota free tier 15 request/phút | `ask` tự chờ 60 s rồi hỏi lại (đã có) | môi trường |
| vòng 1 | F | `latest` trống trong khi README ghi `desired` = `latest`; reason đổi qua lại `ActorTemplatePending`/`Retrying` | golden snapshot dựng thất bại nên không có revision thành công | sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 1 | F | `log_skill` cắt dòng log ở 400 ký tự → mất đúng câu lỗi; `sleep 90` đoán thời gian | dòng log JSON dài | `log_skill` chỉ in trường `message`; thêm `cho_loi` chờ tới khi Ready báo `golden build failed` | hướng dẫn |
| vòng 1 | G | README chờ controller chặn tên `release/notes` | controller không kiểm tên skill | ghi kết quả ❌ vào nhận định 10, sửa Mong đợi | hướng dẫn (mong đợi) |
| vòng 2 | — | không gặp lỗi | | | |

## Đánh giá

Theo [`danh-gia/tieu-chi.md`](../../danh-gia/tieu-chi.md).

**Ưu điểm**

- Skill/plugin đóng gói OCI, pin digest → tái lập được; đổi skill = revision mới, Session cũ không bị ảnh hưởng
- API chặn đúng 4 lỗi khai báo; lỗi kéo image hiện ngay trong Ready message

**Nhược điểm / giới hạn**

- Nhiều lỗi chỉ lộ ra khi dựng golden snapshot (Claude-format, >10000 entry, git) — phải đọc log worker
- Nguồn `git` không chạy ở 1.0.1 (sandbox không có egress tới github); controller không kiểm tên skill có `/`
- Docs nói skill mount read-only, thực tế ghi được; giới hạn 29 image OCI chỉ báo khi dựng ActorTemplate

**Tradeoff**

- Nguồn bất biến (pin digest) → tái lập và an toàn, nhưng mỗi lần sửa skill phải build, đẩy, sửa AgentTemplate
- Kiểm tra muộn: sai digest/định dạng chỉ lộ khi agent khởi động, và chỉ trong log worker

**Nên dùng khi / Không nên dùng khi**

- Nên: đóng gói quy trình lặp lại (script + hướng dẫn) thành skill OCI pin digest
- Không nên: dùng nguồn `git`/S3 ở 1.0.1; tin rằng skill là read-only

**Điểm**

| T1 | T2 | T3 | T4 | T5 | T6 | T7 | T8 | T9 |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 3 | 3 | 3 | — | 4 | 3 | — | — | — |

- T1 = 3: OCI chạy tốt; git chưa chạy, docs mâu thuẫn về read-only
- T2 = 3: pin digest; nhưng `/skills` ghi được, image công khai ai cũng kéo được
- T3 = 3: lỗi khai báo bị chặn sớm, lỗi nội dung chỉ thấy trong log worker
- T5 = 4: skill + plugin + allowlist, chuẩn Agent Plugins
- T6 = 3: phải tự build/đẩy image, registry phải public

**Số đo**

| Đo gì | Cách đo | Số lần | Kết quả | Môi trường |
|---|---|---|---|---|
| Agent có skill tới `Ready` (gồm kéo image từ ttl.sh) | bước C | 2 | 12,4 s · 15,4 s | worker kéo qua Internet |
| Đổi digest → revision mới `Ready` | bước D | 2 | 8,5 s · 8,5 s | |

## Rút ra

- Cập nhật ma trận (TL-08, TL-09), `docs/troubleshooting.md` (lỗi skill chỉ có trong log worker), UC03

## Câu hỏi mở

- `mcp.json` trong plugin (MCP server `streamable-http` bên ngoài): egress được suy ra từ AgentTemplate, mà nội dung plugin chỉ biết lúc khởi động → có bị egress chặn không? (chưa thử trong lab này)

## Dọn dẹp

```bash
kagent agent session list          # còn Session nào thì: del <ID>
kubectl delete -f $M/05-loi-bien-dich.yaml -f $M/03-loi-luc-chay.yaml -f $M/02-plugin.yaml -f $M/01-skill.yaml --ignore-not-found
podman rmi $(podman images --format '{{.Repository}}:{{.Tag}}' | grep kagent-lab23-)
rm -rf $B
# Image trên ttl.sh tự hết hạn sau 24 giờ. Đóng port-forward ở terminal 1 (Ctrl-C)
```
