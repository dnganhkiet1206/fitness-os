/**
 * One command that proves the room is sound.
 *
 *   node tools/check.mjs
 *
 * ── why this exists ──
 *
 * It exists because of a wasted half hour that looked like a broken toolchain
 * and was not one.
 *
 * The repository root is the project's **previous life**: a Vite web app whose
 * `src/` is long gone but whose `tsconfig.json` is still there, still carrying
 * a deprecated `baseUrl` and still pointing `@/*` at a directory that does not
 * exist. The app is `native/`, with its own Expo tsconfig. Run `npx tsc` with
 * the working directory drifted one level up — which `cd`-ing to the repo root
 * for a `git` command is enough to do — and you get
 *
 *     tsconfig.json(5,5): error TS5101: Option 'baseUrl' is deprecated
 *
 * from a config the app has nothing to do with, and it reads exactly like the
 * app's own build breaking. It is not. Nothing was wrong.
 *
 * So the first thing this does is **refuse to run from anywhere else**. A check
 * whose result depends on where you were standing is not a check, and the fix
 * for that class of mistake is to make the mistake impossible rather than to
 * remember not to make it.
 *
 * ── what it runs ──
 *
 * Only the checks that *assert* — the ones with a right answer and a non-zero
 * exit. The tools that draw pictures (`preview`, `gaze`, `weather`, `bugs`,
 * `wardrobe`) are for looking at and are not run here; a screenshot nobody
 * opens proves nothing.
 *
 * ── what this cannot see, and what does ──
 *
 * Everything here reads the code. That is a real limit rather than a
 * theoretical one: three bugs shipped past a green run of this suite, and each
 * needed the app to actually run before it was visible.
 *
 *   - Sign In did nothing when a field was blank — an early `return` is
 *     ordinary code and no rule here has an opinion about it.
 *   - Twelve `isError` branches were unreachable, because the query functions
 *     below them swallowed the error and resolved successfully.
 *   - One failing query blanked the entire app for ever.
 *
 *     node tools/live.mjs
 *
 * builds a web bundle, boots every screen in a headless browser against a fake
 * server in three states, and asserts. It is deliberately not a step below: it
 * takes minutes, and a suite people stop running is worth less than a slower
 * one they run on purpose. Run it before anything ships.
 *
 *     node tools/koa-breath.mjs
 *
 * is the same idea pointed at one thing that only exists over time: it watches
 * the character's own transform for thirty-five seconds at two hours of the
 * day. It found what every rule here missed — the breath taking its *pace* from
 * the state while its *depth* stayed the literal the file shipped with, so
 * asleep and wide awake both rose exactly seven points.
 */
import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const NATIVE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

if (process.cwd() !== NATIVE) {
  console.error(
    `chạy từ ${process.cwd()}\n` +
      `phải chạy từ ${NATIVE}\n\n` +
      'Thư mục gốc của repo có một tsconfig.json cũ từ bản web Vite — nó vẫn\n' +
      'còn `baseUrl` đã bị bỏ và trỏ `@/*` vào ./src, thứ không còn tồn tại.\n' +
      'Chạy tsc ở đó sẽ báo TS5101 và trông y như app hỏng.',
  );
  process.exit(2);
}
if (!existsSync(path.join(NATIVE, 'app.json'))) {
  console.error('không thấy app.json — đây không phải thư mục app');
  process.exit(2);
}

/**
 * `budget.mjs` rasterises the room in a browser, and Playwright is not a
 * dependency of this app — it is whatever the machine happens to have. When it
 * is installed globally rather than in `node_modules`, `createRequire` inside
 * the tool cannot see it and the step dies with a bare `MODULE_NOT_FOUND`
 * stack, which reads exactly like the room being broken and is nothing of the
 * kind. Same class of mistake as the `tsconfig.json` above: the check failing
 * for a reason that has nothing to do with what it checks.
 *
 * So the global root is put on `NODE_PATH` when the local one has no
 * Playwright. If neither has it the step still fails, but it fails saying so.
 */
const env = { ...process.env };
if (!existsSync(path.join(NATIVE, 'node_modules', 'playwright'))) {
  try {
    const global = execFileSync('npm', ['root', '-g'], { encoding: 'utf8' }).trim();
    if (existsSync(path.join(global, 'playwright'))) {
      env.NODE_PATH = env.NODE_PATH ? `${env.NODE_PATH}:${global}` : global;
    }
  } catch {
    // leave NODE_PATH alone; the step below will say what is missing
  }
}

const STEPS = [
  /*
    First, because `tsc` is downstream of it.

    `router.d.ts` is written by the dev server and gitignored, so on any
    checkout where `expo start` has not run since a page was added, typed
    routes report a perfectly good `router.push('/templates')` as an error
    listing 157 other routes. That reads exactly like a routing mistake and is
    a stale generated file — the same class as the tsconfig above.
  */
  ['route đã sinh', 'node', ['tools/typed-routes.mjs']],
  ['lối vào', 'node', ['tools/reachable.mjs']],
  ['kiểu dữ liệu', 'npx', ['tsc', '--noEmit']],
  /*
    Early, and right after `tsc`, because it catches a class `tsc` cannot see
    at all: a string rendered outside `<Text>`. That is legal TypeScript and a
    hard crash at runtime, and the stack RN prints for it names no file in this
    app — so without this step the only way to find one is to open every screen.
  */
  ['chữ ngoài Text', 'node', ['tools/stray-text.mjs']],
  ['cửa sổ ngày', 'node', ['tools/day-window.mjs']],
  ['backend', 'node', ['tools/backend-config.mjs']],
  ['mép biểu đồ', 'node', ['tools/chart-edges.mjs']],
  ['hàng vuốt', 'node', ['tools/swipe.mjs']],
  /*
    `swipe.mjs` canh CẤU TRÚC (có lối khác, nhãn VoiceOver, số nút, thứ tự).
    Bước này canh SỐ HỌC của cử chỉ, và cố ý không có ý kiến gì về phần trình
    bày: `friction` là số CHIA nên 2 làm hàng đi nửa quãng ngón tay, và ngưỡng
    cam kết phải nhân theo số nút vì quãng mở là `OPEN_W × số nút`.
  */
  ['số học cú vuốt', 'node', ['tools/swipe-commit.mjs']],
  /*
    Và hàng vuốt được phải ĐỤC: tấm nút nằm SAU nó, nên lớp trước trong suốt
    thì nút hiện xuyên qua chính hàng. `todo-card.tsx` đã gặp và ghi vào chú
    thích của nó; `sessions.tsx` mắc lại y hệt, vì bài học nằm trong một tệp
    khác chứ không nằm trong một luật. Chỉ lộ ra ở GIỮA một cú kéo.
  */
  ['hàng vuốt đục', 'node', ['tools/swipe-opaque.mjs']],
  /*
    Và một lớp lỗi rộng hơn cú vuốt: hai style hoạt hoạ cùng đặt `transform`
    trên một View thì RN gộp theo THUỘC TÍNH — cái sau xoá trọn vẹn cái trước.
    Thứ bị mất vẫn chạy đúng trên UI thread, chỉ là không ai nhìn thấy nó nữa.
    Đã xảy ra thật ở `swipe-row.tsx` và không cửa nào khác bắt được.
  */
  ['gộp transform', 'node', ['tools/transform-merge.mjs']],
  ['hiệu ứng thu lại', 'node', ['tools/retract.mjs']],
  ['gốc cử chỉ', 'node', ['tools/gesture-root.mjs']],
  ['hero khi cuộn', 'node', ['tools/hero-scroll.mjs']],
  ['đầu trang sheet', 'node', ['tools/sheet-header.mjs']],
  ['thước cân nặng', 'node', ['tools/weight-ruler.mjs']],
  ['chiếc cân', 'node', ['tools/body-scale.mjs']],
  ['chất liệu kính', 'node', ['tools/glass-material.mjs']],
  ['đồng hồ Koa khi cuộn', 'node', ['tools/koa-scroll-pause.mjs']],
  ['chấm chỉ trang', 'node', ['tools/pip-bleed.mjs']],
  ['câu chữ thẻ sẵn sàng', 'node', ['tools/readiness-copy.mjs']],
  ['ghi lại là sửa', 'node', ['tools/same-day-entry.mjs']],
  ['nhận xét giấc ngủ', 'node', ['tools/sleep-note.mjs']],
  ['giấc chính của ngày', 'node', ['tools/main-sleep.mjs']],
  ['sheet giải thích thẻ hero', 'node', ['tools/activity-explainer.mjs']],
  ['cửa sổ lớp aura', 'node', ['tools/aura-window.mjs']],
  ['aura trạng thái nghỉ', 'node', ['tools/resting-aura.mjs']],
  ['Dynamic Type', 'node', ['tools/dynamic-type.mjs']],
  ['cách Expander mở ra', 'node', ['tools/reveal-clip.mjs']],
  ['hiệu ứng vào', 'node', ['tools/entrance-once.mjs']],
  ['hiệu ứng vào toàn app', 'node', ['tools/entrance-app.mjs']],
  ['avatar tài khoản', 'node', ['tools/account-avatar.mjs']],
  ['lối vào sắp xếp', 'node', ['tools/edit-entry.mjs']],
  ['kéo thả đổi thứ tự', 'node', ['tools/drag-reorder.mjs']],
  ['cú đáp khi thả', 'node', ['tools/drag-settle.mjs']],
  ['mô hình lò xo', 'node', ['tools/spring-model.mjs']],
  ['đích runOnJS', 'node', ['tools/runonjs-stable.mjs']],
  ['ghim gói native', 'node', ['tools/native-pin.mjs']],
  ['calo tiêu hao', 'node', ['tools/energy-model.mjs']],
  ['độ dài một đêm', 'node', ['tools/sleep-length.mjs']],
  ['src sạch', 'node', ['tools/src-clean.mjs']],
  ['Health làm chủ chỉ số', 'node', ['tools/health-owned.mjs']],
  ['thẻ hôm nay mời gì', 'node', ['tools/today-cta.mjs']],
  ['thẻ workout hero', 'node', ['tools/workout-hero-card.mjs']],
  ['thẻ cần làm', 'node', ['tools/todo-card.mjs']],
  ['gọi được từ worklet', 'node', ['tools/worklet-callable.mjs']],
  ['icon một nghĩa', 'node', ['tools/glyph-meaning.mjs']],
  ['mốc giấc ngủ', 'node', ['tools/sleep-goal-line.mjs']],
  ['cốc nước', 'node', ['tools/water-glass.mjs']],
  ['cột trong fixture', 'node', ['tools/fixture-schema.mjs']],
  ['hàng nút góc trên', 'node', ['tools/top-chrome.mjs']],
  ['màu của trang', 'node', ['tools/page-tint.mjs']],
  ['màu chữ', 'node', ['tools/text-color.mjs']],
  ['chữ trùng màu nền', 'node', ['tools/same-color.mjs']],
  ['huy chương một bản vẽ', 'node', ['tools/medal-single.mjs']],
  ['vệt sáng trong ray', 'node', ['tools/pill-mount.mjs']],
  ['màu thanh tab', 'node', ['tools/tab-tint.mjs']],
  ['đường cong điểm ngủ', 'node', ['tools/sleep-curve.mjs']],
  ['nhật ký sự cố', 'node', ['tools/crash-log.mjs']],
  /* Cạnh nhật ký sự cố, vì hai bước trả lời hai nửa của cùng một câu: cái gì
     GHI LẠI được khi app hỏng, và app có còn đứng được sau đó không. */
  ['biên bắt lỗi', 'node', ['tools/error-boundary.mjs']],
  /* Bộ khung của 14 bước dùng PostgreSQL — một luật TĨNH, nên nó rẻ và nó chạy
     ngay cả trên máy không có PostgreSQL, đúng chỗ cần: bắt một bước mới viết
     theo lối chỉ-chạy-dưới-root ở ngày nó được viết. */
  ['bộ khung PostgreSQL', 'node', ['tools/pg-harness.mjs']],
  /* Ngay sau nhật ký sự cố, vì hai tệp trả lời hai nửa của cùng một câu hỏi:
     cái gì được GHI LẠI khi app chết, và cái gì được phép RỜI KHỎI máy. */
  ['lọc telemetry', 'node', ['tools/telemetry-scrub.mjs']],
  /* `ci-preflight` KHÔNG nằm ở đây: trên máy của người viết mã, thiếu PostgreSQL
     là chuyện bình thường và bỏ qua là đúng. `ci-workflow` thì có, vì nó chỉ đọc
     một tệp YAML và nó canh chỗ dễ mục nhất — một cổng vẫn chạy mà thôi chặn. */
  ['cổng CI', 'node', ['tools/ci-workflow.mjs']],
  /* Cạnh cổng CI, vì cùng một loại: cả hai canh thứ chạy TRƯỚC mã app và hỏng
     theo kiểu không ai đọc. Patch chạy ở `postinstall`, tức trước mọi thứ, và
     một patch lệch phiên bản vẫn in `✔` — nó chỉ để lại một cảnh báo đứng cạnh
     lỗi biên dịch của người khác và trông như thủ phạm (A12). */
  ['trôi patch', 'node', ['tools/patch-drift.mjs']],
  ['rãnh vòng tròn', 'node', ['tools/ring-track.mjs']],
  ['lớp phủ tấm nội dung', 'node', ['tools/sheet-scrim.mjs']],
  ['nút lồng trong nút', 'node', ['tools/a11y-swallow.mjs']],
  ['builder a11y/i18n', 'node', ['tools/builder-a11y.mjs']],
  ['hình dạng cây theo theme', 'node', ['tools/theme-shape.mjs']],
  ['thứ tự worklet', 'node', ['tools/worklet-tdz.mjs']],
  ['tranh chấp hiệu ứng', 'node', ['tools/anim-conflict.mjs']],
  ['kiểu icon macro', 'node', ['tools/macro-icon-style.mjs']],
  ['vùng chạm', 'node', ['tools/tap-target.mjs']],
  ['một khái niệm một tên', 'node', ['tools/one-name.mjs']],
  ['hai chế độ của deck', 'node', ['tools/carousel-modes.mjs']],
  ['database của edge function', 'node', ['tools/edge-db.mjs']],
  ['ranh giới AI', 'node', ['tools/ai-boundary.mjs']],
  ['xác thực edge function', 'node', ['tools/edge-auth.mjs']],
  ['dữ liệu truy vấn', 'node', ['tools/persisted-query.mjs']],
  ['mép lớp nền', 'node', ['tools/aura-edge.mjs']],
  ['số thật của buổi tập', 'node', ['tools/plan-actuals.mjs']],
  /* Thẻ bài tập đã xong thì thu lại, và thu lại không được làm mất gì. Hai
     cách hỏng đều im lặng: dòng tóm tắt đọc KẾ HOẠCH thay vì thứ đã làm (luật
     CHẠY thật hàm quyết định, gồm đúng ca giao 7,5 mà nâng 10), và thân thẻ bị
     GỠ thay vì bị cắt — trông y hệt trên ảnh, nhưng số vừa gõ chưa lưu bay mất. */
  ['thu thẻ bài tập', 'node', ['tools/plan-collapse.mjs']],
  /* Một truy vấn về HÔM NAY mà không ai làm cũ đi thì màn hình ĐANG MỞ giữ số
     cũ tới khi người dùng tự kéo. `live.mjs` không bao giờ thấy được lỗi này —
     mỗi ảnh chụp là một lần mount, tức đúng ca duy nhất nó không xảy ra. Hai
     khoá nuôi thẻ Hoạt động đã nằm ngoài mọi danh sách, và chủ dự án nhìn thấy
     trước công cụ. */
  ['hôm nay còn tươi', 'node', ['tools/today-fresh.mjs']],
  /* Anh em của luật trên, cùng một họ: cả hai canh THỜI ĐIỂM, thứ mà ảnh chụp
     không có trục để đo. Một cú rung `selection`/`impact` nghĩa là "tôi nhận
     rồi" nên phải nổ lúc chạm; đặt trong `onSuccess` thì nó nổ khi máy chủ trả
     lời, muộn hơn ngón tay hàng trăm mili-giây — và web thì không có haptic để
     `live.mjs` nhìn thấy. */
  ['phản hồi chạm', 'node', ['tools/tap-feedback.mjs']],
  /* Số LẦN phải mang nhãn, y như tạ mang `kg` — chủ dự án khoanh đỏ cả một cột
     số và hỏi nó là gì. Một CÁI CHỐT chứ không phải định luật: bản tổng quát
     đòi mọi dấu `×` phải có đơn vị đã đỏ ở ba màn, vì `×2` cho hai phần ăn tự
     nói hết nghĩa. `live.mjs` chụp được dãy số ấy mà không đọc được nó. */
  ['đơn vị số lần', 'node', ['tools/rep-unit.mjs']],
  /* Vùng mù nằm GIỮA `dead-schema` (hỏi cả bảng) và `activity` (hỏi cột có ai
     ghi): một cột được ghi bằng hằng RỖNG gõ cứng thoả cả hai câu hỏi ấy trong
     khi mọi màn đọc nó đã tắt vĩnh viễn. `pain_flags` sống như thế từ ngày ra
     đời, và chủ dự án tìm ô nhập không thấy mới lộ. */
  ['người ghi rỗng', 'node', ['tools/empty-writer.mjs']],
  /* Chỗ hổng TẦNG THỨ BA: mọi luật màu khác đo chữ trên trang hoặc trên thẻ,
     không luật nào hỏi "còn khi nó nằm trong một ô lõm TRONG thẻ thì sao". Bản
     tối cộng dồn lớp phủ trắng nên tầng ba sáng hơn hẳn, và chữ mờ ở đó chỉ
     còn 4,04:1 — dưới sàn, suốt từ khi ô macro ra đời. */
  ['nền của chữ mờ', 'node', ['tools/muted-ground.mjs']],
  ['quyền của migration', 'node', ['tools/migration-privileges.mjs']],
  ['thứ tự migration', 'node', ['tools/migration-timestamp.mjs']],
  ['deck thẻ', 'node', ['tools/card-deck.mjs']],
  ['tài liệu nối backend', 'node', ['tools/backend-doc.mjs']],
  ['vùng chạm', 'node', ['tools/tap-targets.mjs']],
  ['kinh tế', 'node', ['tools/economy.mjs']],
  ['lỗi edge', 'node', ['tools/edge-failure.mjs']],
  ['worklet', 'node', ['tools/koa-studio/worklets.mjs']],
  ['ánh sáng nền', 'node', ['tools/ambient.mjs']],
  ['trục nước', 'node', ['tools/water-scale.mjs']],
  ['đường cân nặng', 'node', ['tools/curve.mjs']],
  ['nhóm cơ', 'node', ['tools/muscle-map.mjs']],
  ['nghỉ/gắng sức', 'node', ['tools/prescription.mjs']],
  ['tuần tập', 'node', ['tools/week.mjs']],
  ['kế hoạch tuần', 'node', ['tools/plan-week.mjs']],
  ['chốt bấm dồn', 'node', ['tools/nav-guard.mjs']],
  ['thao tác async: chỉ lượt hợp lệ được ghi (#157)', 'node', ['tools/operation.mjs']],
  ['ghi khi mất mạng: mọi thao tác khai lớp (#161)', 'node', ['tools/offline-class.mjs']],
  ['ảnh thư viện app cho bài Cộng đồng (#163)', 'node', ['tools/community-art.mjs']],
  ['"N bài mới" giữ bài mới khi đang đọc giữa feed (#160)', 'node', ['tools/feed-hold.mjs']],
  ['prop cuộn của Screen tới cả ba bố cục', 'node', ['tools/screen-scroll-props.mjs']],
  ['bình luận một tầng và @handle (#30)', 'node', ['tools/comment-thread.mjs']],
  ['phân trang feed (#20)', 'node', ['tools/feed-page.mjs']],
  ['kéo để tải lại', 'node', ['tools/refreshable.mjs']],
  ['đồng hồ nghỉ', 'node', ['tools/rest-timer.mjs']],
  ['live activity không mồ côi (#198)', 'node', ['tools/rest-live-activity.mjs']],
  ['trạng thái mạng', 'node', ['tools/net-status.mjs']],
  ['bóng khi tải', 'node', ['tools/skeleton.mjs']],
  ['bố cục Today', 'node', ['tools/widgets.mjs']],
  ['khẩu phần', 'node', ['tools/servings.mjs']],
  ['ăn lại bữa', 'node', ['tools/repeat-meal.mjs']],
  ['nhắc nhở', 'node', ['tools/reminders.mjs']],
  ['bữa đã ghi', 'node', ['tools/planned-meal.mjs']],
  ['vòng hoạt động', 'node', ['tools/activity.mjs']],
  ['đối chiếu tập', 'node', ['tools/day-progress.mjs']],
  ['nhắc trợ giúp', 'node', ['tools/help-nudge.mjs']],
  ['thẻ tập luyện', 'node', ['tools/training-card.mjs']],
  ['ẩn thanh tab', 'node', ['tools/tab-bar-hide.mjs']],
  ['thang chữ', 'node', ['tools/type-scale.mjs']],
  /*
    The page is #070708, so a black drop shadow under a dark pill is black on
    black — a compositing pass that separates nothing. Every pill lifts in its
    own accent instead, the rule `neon-toast.tsx` established. The failure this
    catches is somebody tidying a tinted shadow into `'#000'` because that is
    what shadows are: nothing breaks, every check stays green, and the pills
    quietly lie flat again.
  */
  ['pill nổi', 'node', ['tools/raised-pill.mjs']],
  ['hình huy hiệu', 'node', ['tools/glyph-collision.mjs']],
  /*
    Cùng một lỗi "hai thứ đeo chung một dấu" như trên, nhưng ở thẻ Sinh trắc học
    — nơi công cụ kia không soi tới, vì nó chỉ đọc trang trợ lý. Ở đó `Wind` đã
    dùng cho cả VO₂max lẫn nhịp thở suốt thời gian ấy.
  */
  ['dấu sinh trắc', 'node', ['tools/biometric-icons.mjs']],
  /*
    Logo trên đầu Today lấy cỡ từ TỈ LỆ NÉT của một tệp .png, không từ một con
    số ai đó gõ. Dựng lại icon với lề khác là hợp lệ với `make-app-icon.mjs` và
    không có gì báo — trừ bước này.
  */
  ['dấu thương hiệu', 'node', ['tools/brand-lockup.mjs']],
  /*
    Hai bảng màu, và phép đo đã lái cả thiết kế của bảng thứ hai: 26 token của
    bản tối đo trên nền giấy ra 1,10–3,64:1, KHÔNG cái nào tới sàn chữ. Bước này
    chạy lại phép đo ấy trên cả hai bảng mỗi lần, và đếm phần chưa chuyển để
    "xong" không bị đọc thành "xong hết".
  */
  ['bảng màu', 'node', ['tools/palette.mjs']],
  /*
    Giai đoạn 2 sửa bản SÁNG và hứa bản TỐI không đổi một ký tự. Bước này giữ
    lời hứa ấy bằng một cái mốc ĐÓNG BĂNG thành dữ liệu, không phải bằng `git
    diff` với `HEAD` — `HEAD` trôi theo từng commit, nên một thay đổi lọt qua ở
    commit trước sẽ không bao giờ bị bắt lại nữa.
  */
  ['bản tối đóng băng', 'node', ['tools/dark-frozen.mjs']],
  /*
    Ba giai đoạn ngủ chỉ có nghĩa CẠNH NHAU. Bản sáng mã hoá chúng ngược — nông
    10,30:1 còn sâu 4,96 — vì ba màu được chọn ở ba chỗ bằng ba cách, và không
    phép kiểm nào nhìn cả ba cùng lúc trên nền giấy.
  */
  ['dải giai đoạn ngủ', 'node', ['tools/sleep-ramp.mjs']],
  /*
    Bề mặt trung tính giữ bố cục; màu tín hiệu là DẤU. Bước này bắt hình dạng
    tĩnh của cái hỏng — một nền tín hiệu tự khai chiếm hết chỗ của cha theo cả
    hai chiều — chứ không đo diện tích thật, thứ chỉ có lúc chạy.
  */
  ['diện tích màu tín hiệu', 'node', ['tools/tint-area.mjs']],
  /*
    Trên giấy, một lớp phủ MÀU không rọi sáng — nó nhuộm màu và làm tối đi. Và
    trần thì thấp: trắng đặc trên giấy chỉ nâng được 1,097:1, dưới cả đỉnh
    1,125:1 của bản tối. Bước này giữ dải nâng trong khoảng đo được, để không ai
    bù phần thiếu bằng cách thêm màu.
  */
  ['ánh sáng môi trường trên giấy', 'node', ['tools/paper-ambient.mjs']],
  /*
    Koa đứng đè lên thanh chọn của Tiến trình và thẻ Nước của Dinh dưỡng trên
    máy thật. Chỗ đậu không sai — nội dung trôi tới chỗ nó, còn nó chỉ chờ "hết
    cuộn" rồi hiện lại. Bước này giữ ranh giới ấy là một điều KIỂM ĐƯỢC.
  */
  ['ranh giới của Koa', 'node', ['tools/koa-boundary.mjs']],
  /*
    Trên giấy, bụng và mặt của Koa đo được 1,01:1 — khối bên trong trùng luôn
    với tờ giấy, nên nhân vật đọc ra là một hình viền RỖNG. Bước này đo trên
    chính màu sẽ được vẽ, và cố ý KHÔNG đòi mọi mảng trang trí đạt sàn WCAG.
  */
  ['Koa trên giấy', 'node', ['tools/koa-paper.mjs']],
  /*
    `palette.mjs` đo TƯƠNG PHẢN, và một màu đạt 4,5:1 vẫn có thể là bùn — ảnh
    máy thật cho thấy carbs ra nâu và "vừa phải" ra ô-liu trong khi cả hai đều
    qua sàn. Bước này đo SẮC ĐỘ, thứ tương phản không nói được.
  */
  ['sắc độ màu tín hiệu', 'node', ['tools/signal-chroma.mjs']],
  /*
    Và vàng là sắc DUY NHẤT mà bước trên không cứu được bằng độ sáng: ở sắc 95°
    trần chroma của sàn chữ là 0,110, hết. Nên nó được tách làm hai vai vẽ —
    một cho chữ, một cho hình — và bước này canh cả hai vế: không lẫn vai, và
    vẫn là MỘT màu.
  */
  ['vai chữ / vai đồ hoạ', 'node', ['tools/role-split.mjs']],
  /*
    Và một hằng số DẪN XUẤT phải đi theo thứ nó được dẫn từ đó. Ba điểm dừng
    sâu của cung sẵn sàng dẫn từ token trạng thái; GĐ2C.2 nâng token mà bảng
    dẫn xuất ở nguyên, nên độ dốc tụt từ ΔL 0,055 xuống 0,016 và không bước nào
    thấy — phải tới ảnh chụp máy thật. Bước này dẫn lại rồi so.
  */
  ['độ dốc cung sẵn sàng', 'node', ['tools/arc-slope.mjs']],
  ['phạm vi hook', 'node', ['tools/hook-scope.mjs']],
  ['bề mặt đóng băng', 'node', ['tools/frozen-surface.mjs']],
  ['mặt hàng vuốt', 'node', ['tools/row-surface.mjs']],
  ['khoá bảng màu', 'node', ['tools/palette-key.mjs']],
  ['ngôn ngữ AI', 'node', ['tools/ai-language.mjs']],
  ['worklet đo được', 'node', ['tools/measured-worklet.mjs']],
  ['giọng linh vật', 'node', ['tools/mascot-voice.mjs']],
  ['bàn phím', 'node', ['tools/keyboard.mjs']],
  ['đọc trên kính', 'node', ['tools/glass-legibility.mjs']],
  ['gợi ý trợ lý', 'node', ['tools/suggestions.mjs']],
  ['lời tóm tắt', 'node', ['tools/brief.mjs']],
  ['phân tích chỉ số', 'node', ['tools/metric-analysis.mjs']],
  ['insight hôm nay', 'node', ['tools/insight.mjs']],
  ['trò chuyện coach', 'node', ['tools/coach-chat.mjs']],
  ['chi phí aura', 'node', ['tools/aura-cost.mjs']],
  ['luật chuyển động', 'node', ['tools/motion.mjs']],
  /*
    Five screens each built the same segmented control by hand, and none of them
    moved: pressing a segment cut the highlight from one box to the next between
    frames. One of the five had already rotted — the mascot room kept all its
    tab styles after the markup using them was gone.
  */
  ['segmented', 'node', ['tools/segmented.mjs']],
  ['dấu chọn di chuyển', 'node', ['tools/pick-row.mjs']],
  ['thanh tiến độ', 'node', ['tools/progress-bar.mjs']],
  ['nguồn sức khoẻ', 'node', ['tools/health-source.mjs']],
  /*
    The Apple Health sleep and workout import had never written a row. The
    upserts chose `ON CONFLICT (user_id, external_id)` against a **partial**
    unique index, which Postgres cannot infer as an arbiter unless the statement
    repeats the predicate — and PostgREST's `on_conflict` sends column names
    only. Every one was refused with 42P10 (measured on PostgreSQL 16.13), and
    neither call site read its error, so the sync reported success over it.

    So this reads the constraints out of `supabase/migrations/` and checks every
    `onConflict` in the app against them; it also holds the two properties that
    kept the failure invisible — every write and every select in the sync must
    take its `error`, and the sync must not decide a row's existence by reading
    first.
  */
  ['đồng bộ sức khoẻ', 'node', ['tools/health-sync.mjs']],
  ['quyền kinh tế', 'node', ['tools/economy-authority.mjs']],
  ['trí nhớ coach', 'node', ['tools/coach-memory.mjs']],
  ['lớp AI', 'node', ['tools/ai-coach.mjs']],
  ['quyền lợi gói', 'node', ['tools/entitlement.mjs']],
  ['vòng đời quyền lợi', 'node', ['tools/entitlements.mjs']],
  ['sửa sai được', 'node', ['tools/correctable.mjs']],
  ['rỗng ≠ hỏng', 'node', ['tools/empty-vs-failed.mjs']],
  ['hợp lý sinh lý', 'node', ['tools/plausible.mjs']],
  ['mục tiêu dinh dưỡng', 'node', ['tools/nutrition-targets.mjs']],
  ['TDEE thích ứng', 'node', ['tools/adaptive-tdee.mjs']],
  ['sẵn sàng deploy', 'node', ['tools/deployable.mjs']],
  ['ghi khi mất mạng', 'node', ['tools/offline-durable.mjs']],
  /*
    `offline-durable.mjs` proves the queue works, and every one of its rules is
    about a call site that *already uses* the key. Three things it therefore
    cannot see, all of which had shipped: a screen that finishes a workout with
    no durable path at all (the week's day panel — the one people tick sets on
    while training); an offline branch outside the button's double-submit guard,
    so a second tap during the dismiss animation queues the same session twice;
    and a replay whose verb differs from the online write it exists to repeat —
    `insert` into a table the online path upserts, refused by every day that
    already has a row, inside `resumePausedMutations` where no screen hears it.
  */
  ['gửi khi mất mạng', 'node', ['tools/offline-submit.mjs']],
  ['hàng đợi ngoại tuyến', 'node', ['tools/offline-queue.mjs']],
  ['ngân sách ảnh', 'node', ['tools/photo-budget.mjs']],
  ['dịch thuật', 'node', ['tools/i18n.mjs']],
  /*
    Queue #6 Task 03: ternary song ngữ inline MỚI (`vi ? '…' : '…'`). 266 chỗ
    cũ nằm trong baseline của cổng — cổng chỉ đỏ khi có ternary mới xuất hiện.
    Chữ mới phải đi qua `src/lib/i18n.ts`.
  */
  ['ternary song ngữ', 'node', ['tools/i18n-inline.mjs']],
  /*
    Luồng bảy màn bị thay ở Giai đoạn 3 và chữ của nó nằm lại: 49 khoá không
    màn nào dựng nữa. Bước trên KHÔNG bắt được — nó nói thẳng rằng khoá không
    dùng thì bỏ qua, vì hồi ấy từ điển dùng chung với app web. Nhánh này xoá
    `src/` ở gốc, nên lý do ấy đã hết đúng trong khi câu chữ thì còn.
  */
  ['khoá mồ côi', 'node', ['tools/i18n-orphans.mjs']],
  /*
    #370: ma trận fixture từng chỉ là Markdown liệt kê chuỗi mẫu — không gì
    chạy, không gì đỏ được. Cổng này biến tools/fixture-matrix-data.mjs thành
    assert: khoá đủ 3 locale, plural có bộ chọn và render đúng dạng, label a11y
    mang nội dung động, fixture "dài" đạt ngưỡng cả 3 locale, data deterministic.
  */
  ['ma trận fixture', 'node', ['tools/fixture-matrix.mjs']],
  ['chuyển cảnh onboarding', 'node', ['tools/onboarding-transition.mjs']],
  ['dải trạng thái', 'node', ['tools/status-scrim.mjs']],
  /*
    Two of the four speck planes behind the assistant screens became a picture
    of a body, and a body is not a speck — it is the shape the eye finds first.
    The failure that would not look like one: re-export the artwork without its
    alpha channel and nothing throws, the screen simply gains a black rectangle
    with straight edges over the cards, because #000 is not the app's #070708.
  */
  /*
    Nothing in the app renders its own icon: no screen shows it, nothing imports
    it, and every build succeeds whatever the file contains. The feedback comes
    from App Store Connect — which rejects an alpha channel at *submission*,
    long after every build has been green — or from somebody's home screen,
    where artwork that was already rounded gets rounded a second time and leaves
    pale slivers around the mask.
  */
  ['icon app', 'node', ['tools/app-icon.mjs']],
  ['ngân sách vẽ', 'node', ['tools/koa-studio/budget.mjs']],
  ['camera shop', 'node', ['tools/shop-camera.mjs']],
  ['tư thế mặc đồ', 'node', ['tools/koa-studio/dress.mjs']],
  ['peek sau thẻ', 'node', ['tools/peek.mjs']],
  ['chuỗi ngày', 'node', ['tools/streak.mjs']],
  ['khuôn mặt', 'node', ['tools/mascot-face.mjs']],
  ['mô hình cá nhân', 'node', ['tools/personalize.mjs']],
  ['icon tô đặc', 'node', ['tools/icon-fill.mjs']],
  ['quyết định Koa', 'node', ['tools/koa-decide.mjs']],
  /*
    Koa used to think everywhere and appear in one place. Now it follows you,
    and that turns three harmless faults into app-wide ones: a query subscription
    on every screen, a layout animation on every screen, and something that
    cannot be switched off.
  */
  ['bạn đồng hành Koa', 'node', ['tools/koa-companion.mjs']],
  /*
    A shortcut whose only failure mode is never appearing. `canOpenURL` answers
    false — silently, with no error — for any scheme missing from
    `LSApplicationQueriesSchemes`, so a forgotten declaration in `app.json`
    filters the row down to nothing on every device for ever, while the code
    reads correctly and `tsc` stays clean.
  */
  ['lối tắt nhạc', 'node', ['tools/music-launch.mjs']],
  ['trạng thái người dùng', 'node', ['tools/user-state.mjs']],
  ['thưởng thử thách', 'node', ['tools/challenge-reward.mjs']],
  ['trạng thái tích luỹ', 'node', ['tools/streak-challenge.mjs']],
  ['hồ sơ và onboarding', 'node', ['tools/profile-onboarding.mjs']],
  ['vòng đời thông báo', 'node', ['tools/notifications.mjs']],
  ['khởi động lạnh', 'node', ['tools/offline-cold-launch.mjs']],
  /*
    A failed write used to put the message PostgreSQL wrote for a developer into
    the pop-up: table names, constraint names, "invalid input syntax for type
    date". Forty-odd call sites passed `e.message` straight through, and there
    was no boundary between a thrown storage error and what a person reads.
  */
  ['copy lỗi', 'node', ['tools/error-copy.mjs']],
  ['ranh giới AI', 'node', ['tools/ai-boundary.mjs']],
  ['xác thực edge function', 'node', ['tools/edge-auth.mjs']],
  ['đường tới nhà cung cấp AI', 'node', ['tools/ai-provider.mjs']],
  ['ranh giới ảnh quét', 'node', ['tools/scan-food-boundary.mjs']],
  ['xoá tài khoản', 'node', ['tools/delete-account.mjs']],
  ['webhook cửa hàng', 'node', ['tools/store-webhook.mjs']],
  ['ranh giới liên chuỗi', 'node', ['tools/cross-chain.mjs']],
  ['daily_logs đồng thời', 'node', ['tools/daily-log-concurrency.mjs']],
  ['huy chương', 'node', ['tools/awards-concurrency.mjs']],
  ['ngữ cảnh Koa', 'node', ['tools/koa-context.mjs']],
  ['mô hình cá nhân', 'node', ['tools/personal-model.mjs']],
  ['ngân sách xuất hiện', 'node', ['tools/mascot-budget.mjs']],
  ['bandit / Thompson', 'node', ['tools/bandit.mjs']],
  ['vòng đời quest', 'node', ['tools/quest-lifecycle.mjs']],
  ['freeze chuỗi ngày', 'node', ['tools/streak-freeze.mjs']],
  ['toàn vẹn kinh tế', 'node', ['tools/economic-integrity.mjs']],
  ['ngày được ghi log', 'node', ['tools/logged-day.mjs']],
  ['trung bình dinh dưỡng', 'node', ['tools/nutrition-averages.mjs']],
  ['ACWR nhất quán', 'node', ['tools/acwr-consistency.mjs']],
  ['khối lượng tập', 'node', ['tools/workload-volume.mjs']],
  ['toàn vẹn đồng bộ buổi tập', 'node', ['tools/workout-sync-integrity.mjs']],
  ['toàn vẹn điểm sẵn sàng', 'node', ['tools/readiness-integrity.mjs']],
  ['lối vào màn hình', 'node', ['tools/entry-points.mjs']],
  ['ngày của lệnh ghi', 'node', ['tools/write-day.mjs']],
  ['hiệu ứng focus', 'node', ['tools/focus-effects.mjs']],
  ['lệnh ghi xác nhận', 'node', ['tools/write-confirmed.mjs']],
  ['tải buổi tập', 'node', ['tools/session-load.mjs']],
  ['mục tiêu → tập luyện', 'node', ['tools/goal-training.mjs']],
  ['điều chỉnh tải', 'node', ['tools/load-progression.mjs']],
  /*
    `load-progression.mjs` runs the engine. This runs the **wiring**, and the
    wiring is where it was wrong: the one screen that turns the engine into a
    sentence handed it the field where the person says how hard *today* felt as
    the `target` the engine defines as what the workout *asks for*. Same history,
    type 6 and it says ease off, type 9 and it says add ten per cent — the harder
    you call today, the more load it offers.

    Plus the guard that switched itself off: two of the three gates on "add load"
    are keyed on a confidence that `useUserState` returns as `none` whenever the
    streak is not already in the query cache, which the first launch of any new
    day guarantees.
  */
  ['dây nối điều chỉnh tải', 'node', ['tools/progression.mjs']],
  ['lệnh ghi có người nghe', 'node', ['tools/write-heard.mjs']],
  /*
    Mặc định của React Query là TẠM DỪNG mutation khi mất mạng — không chạy,
    không onError. #45 và #49 chuyển từng chỗ; đây là cửa cho chỗ MỚI: mỗi
    useMutation phải xếp hàng bền, hoặc là nhánh online có lời khai kiểm được
    (kind có trình phát lại, và mọi chỗ gọi có đường xếp hàng cùng kind).
  */
  ['mất mạng có đường', 'node', ['tools/offline-path.mjs']],
  /* Lời nhắc nhận thưởng (#60) tính "còn mấy ngày" bằng một con số mà SQL của
     tổng quan quyết định. Hai con số, hai ngôn ngữ: luật đòi chúng là một. */
  ['cửa sổ nhận thưởng', 'node', ['tools/claim-window.mjs']],
  ['hộp hỏi lại trên web', 'node', ['tools/web-alert.mjs']],
  ['lỗi ghi được ném', 'node', ['tools/error-thrown.mjs']],
  ['chữ ký RPC', 'node', ['tools/rpc-signatures.mjs']],
  /* Mỗi kịch bản SQL có ít nhất một ca đột biến nhắm vào nó (#79, #81, #82).
     Không cần Postgres: đọc nhãn ASSERT của các bộ và `b_cases.py`. Thêm một
     kịch bản mà không kèm ca phá thử nó thì đỏ, và nêu đúng nhãn. Phép phá
     thật (Postgres) chạy ở CI `sql-community.yml` (#78). */
  ['phủ đột biến SQL', 'python3', ['../supabase/tests/community/b_reverse.py', '--coverage']],
  ['cột bảng', 'node', ['tools/type-columns.mjs']],
  /* Câu đếm tiếng Anh (#67, người làm: B): "{n} days" ở n = 1 đọc thành "1 days".
     Chuỗi mang bộ chọn `{n:day|days}` và được điền bằng `fillCopy`; một khoá có
     bộ chọn mà tới được `.replace(` — thẳng, qua biến, hay qua hàm — thì đỏ. */
  ['câu đếm số ít', 'node', ['tools/plural-copy.mjs']],
  /* `npx tsc` từ một thư mục tạm dùng TypeScript toàn cục ở máy có nó, còn trên
     CI tải gói giả `tsc@2.0.4` — ba bước đỏ ở CI từ 25/09 tới 01/10 mà ở máy
     vẫn xanh. Mọi lời gọi phải chạy từ native/. */
  ['tsc của dự án', 'node', ['tools/tsc-cwd.mjs']],
  /* #164: luật báo số dòng mà bỏ chú thích bằng lối co chuỗi thì báo lệch lên
     đúng bằng số dòng chú thích phía trên chỗ lỗi (nav-guard: 222 cho dòng 329). */
  ['số dòng của luật', 'node', ['tools/strip-lines.mjs']],
  /* #166: màn có ô nhập điền form theo dữ liệu truy vấn qua useFormSeed — một
     useEffect(…, [data]) ghi đè thứ người ta đang gõ dở mỗi lần dữ liệu tải lại. */
  ['điền form', 'node', ['tools/form-seed.mjs']],
  ['trạng thái ô chọn', 'node', ['tools/tab-state.mjs']],
  /* #105: chữ hiện ra đặt dấu MỘT kiểu (cũ: "hoá", "Huỷ"). `i18n.ts` từng có
     `cancel: 'Hủy'` trong khi mọi hộp hỏi lại viết `'Huỷ'`. */
  ['kiểu bỏ dấu', 'node', ['tools/vi-tone.mjs']],
  /* #110: vế live.mjs chỉ đọc màn ĐANG HIỆN — màn trước còn trong DOM với
     display:none sau một cú bấm điều hướng, và vế #108 từng xanh nhờ nó. */
  ['đọc màn đang hiện', 'node', ['tools/live-visible.mjs']],
  /* #107: mẫu "nút phá huỷ" của lượt bấm thử khớp mọi nhãn phá huỷ thật của
     app — mẫu `\b` cũ bỏ sót 33 nhãn "Xoá…", kể cả "Xoá tài khoản". */
  ['nút phá huỷ', 'node', ['tools/press-rules.mjs']],
  ['nút không tên, không vai', 'node', ['tools/unnamed-press.mjs']],
  /* #143: bản vá lạc quan bị gỡ thì phải có lời báo — hoặc ở hook, hoặc ở MỌI chỗ gọi. */
  ['gỡ vá có lời', 'node', ['tools/silent-rollback.mjs']],
  ['kỷ lục cá nhân', 'node', ['tools/personal-record.mjs']],
  ['trí tuệ bài tập', 'node', ['tools/exercise-intelligence.mjs']],
  ['danh tính bài tập', 'node', ['tools/exercise-identity.mjs']],
  ['hướng dẫn bài tập', 'node', ['tools/exercise-guide.mjs']],
  ['media bài tập', 'node', ['tools/exercise-media.mjs']],
  ['bài liên quan', 'node', ['tools/guide-related.mjs']],
  /* Cộng đồng · bài Recipe (#7, người làm: B): CHẠY THẬT hàm đọc payload trên payload hỏng. */
  ['bài Recipe', 'node', ['tools/recipe-post.mjs']],
  ['dữ liệu thế giới giả', 'node', ['tools/fixture-integrity.mjs']],
  /* #130: fixture tìm kiếm của thế giới giả và SQL thật chạy CÙNG một tệp ca
     (search_cases.json); phía SQL ở community_search_shared.test.sql. */
  ['tìm kiếm SQL ↔ fixture', 'node', ['tools/search-parity.mjs']],
  ['thư viện Đã lưu', 'node', ['tools/saved-library.mjs']],
  ['đọc hết theo trang', 'node', ['tools/read-all.mjs']],
  ['việc xếp hàng lên đĩa ngay', 'node', ['tools/persist-paused.mjs']],
  ['phép tính ngày tự chế', 'node', ['tools/day-math.mjs']],
  ['hình dạng cache', 'node', ['tools/cache-shape.mjs']],
  ['nội dung hướng dẫn', 'node', ['tools/guide-content.mjs']],
  ['nhịp thở Koa', 'node', ['tools/koa-idle.mjs']],
  ['giờ nhắc nhở', 'node', ['tools/reminder-timing.mjs']],
  ['đã nối chưa', 'node', ['tools/linked.mjs']],
  ['ghi ngày', 'node', ['tools/daily-log-write.mjs']],
  /* Đối xứng với bước trên: đó là lệnh GHI hỏng mà bị nuốt, đây là lượt ĐỌC
     hỏng mà bị nuốt. Cùng một hậu quả — màn hình nói một câu tự tin về dữ liệu
     nó không có — chỉ khác chiều. */
  ['đọc nửa vời', 'node', ['tools/query-partial.mjs']],
  /* Cùng họ với hai bước trên, vế ĐIỀU HƯỚNG: một màn biết ngày mà đi tay
     không thì thao tác trên ngày cũ rơi vào hôm nay, im lặng. */
  ['mang ngày theo', 'node', ['tools/day-carry.mjs']],
  /* Và vế LẤY LẠI: một nút Hoàn tác phải dựng lại đủ cột, và phải với tới
     được — hai cái bẫy im lặng của cùng một tính năng. */
  ['hoàn tác', 'node', ['tools/undo-safe.mjs']],
  /* Redesign kính: chữ hạng hai phải sống sót qua CẢ chồng trang → wash → lớp
     dập → mặt kính, và hai diện mạo hỏng ngược chiều nhau. */
  ['chồng kính', 'node', ['tools/glass-stack.mjs']],
  /* Bộ chạy soi app; bước này soi BỘ CHẠY. Máy chủ giả bỏ qua `.order()` nên
     nó không đỏ — nó BỊA, và một ảnh chụp bịa còn tệ hơn không có ảnh nào. */
  ['máy chủ giả', 'node', ['tools/fake-rest.mjs']],
  /* #153: tự kiểm dùng FIXTURES không đỏ vì lịch — '2026-09-20' của fake-rest đỏ đúng ngày 27/09. */
  ['lịch không đổi kết quả', 'node', ['tools/date-drift.mjs']],
  /* Luật 2 của lượt quét hẹp tách "chữ của app bị cắt" khỏi nội dung người
     dùng bằng mẫu sinh từ từ điển (#63, #87, người làm: B). Sai về phía nào cũng
     im lặng trong lượt quét, nên các câu đã từng sai được chạy ở đây. */
  ['luật quét hẹp', 'node', ['tools/narrow-rules.mjs']],
  /* SẮC là một đại lượng riêng. Năm phép đo tương phản quanh nó đều xanh trong
     khi nền giấy lật từ hổ phách sang lục-lam — lỗi ấy do chủ dự án nhìn ảnh
     mà tìm ra, không phải công cụ. */
  ['giấy còn là giấy', 'node', ['tools/paper-warmth.mjs']],
  /* Chỗ hổng giữa bốn luật màu: token thì được đo, còn một biểu thức
     `alpha(m.ink, x)` dựng tại chỗ thì không cửa nào có thẩm quyền — và sáu
     chỗ như thế đã tụt xuống 1,84–3,17:1. */
  ['mực mờ', 'node', ['tools/ink-alpha.mjs']],
  /* Một thứ KHÔNG đo được trong mã: `themeVariant` là chỉ thị gửi sang UIKit,
     màu do hệ điều hành chọn ở phía bên kia. Mười chỗ đã gõ cứng `"dark"` trên
     một app CÓ bản sáng, và chỉ máy thật mới lộ ra. */
  ['bộ chọn ngày', 'node', ['tools/date-field.mjs']],
  /* Lỗi KHÔNG nằm trong style mà nằm ở chỗ style ấy được TREO LÊN: cùng dòng
     `backgroundColor: m.inset.bg` là đúng trong một thẻ và vô hình trên trang,
     vì trên giấy `inset.bg` được định nghĩa đúng bằng `background`. Bốn luật
     màu kia đọc StyleSheet như một bảng giá trị rời nên không cửa nào có thẩm
     quyền; luật này đi cây JSX. Cái bẫy đã sập năm lần. */
  ['mặt trên trang', 'node', ['tools/on-page-fill.mjs']],
  /* Cùng họ với `daily-log.mjs` (một phép chiếu, một chỗ): một đại lượng có
     hàm sở hữu rồi thì không màn nào được tự tính lại — cái bẫy đã sập bốn
     lần, lần gần nhất là hai con số cho cùng một đêm trên cùng một màn. */
  ['một định nghĩa', 'node', ['tools/one-definition.mjs']],
  ['phép chiếu ngày', 'node', ['tools/daily-log.mjs']],
  ['bàn giao quét', 'node', ['tools/scan-handoff.mjs']],
  /*
    Reads `supabase/migrations/`, not `src/`. It is here because the bug it was
    written for passed every other check in this file and a real deploy: a
    plpgsql body is not parsed when the function is created, so `FOR UPDATE`
    beside a `SUM` loaded green and raised on every call — the whole shop and
    the streak freeze, dead, with nothing red anywhere.
  */
  ['SQL kinh tế', 'node', ['tools/economy-sql.mjs']],
  /*
    Asks the two questions the other economy rules do not: can this amount get
    past the server's ceiling, and how many ledger rows does one event write.
    `economy-authority.mjs` compares the ceiling only against `CHALLENGE_REWARD`
    (peak exactly 120) so it never saw the 300-coin welcome gift failing, and
    `economy.mjs` prices rewards without counting them, so it never saw a
    finished challenge being paid through two different `ref_key` shapes.
  */
  ['sổ cái thưởng', 'node', ['tools/reward-ledger.mjs']],
  /*
    The four economy rules before this one are all about the server and the
    numbers — payouts against prices, SQL that locks before it decides, amounts
    that fit under the ceiling. None of them can see what happens on the client
    when an economic call *fails*, which is where the coins were going.

    Two shapes, both of which shipped. A latch set before a reward call and
    never released when that call is refused, so the coins are never retried —
    although `UNIQUE(user_id, ref_key)` makes retrying incapable of paying
    twice. And a reward paid *after* the event is recorded as finished: the
    challenge payout wrote `completed: true` first, and `justCompleted` is a
    transition, so one refused payment lost the coins permanently for a
    challenge the app itself had recorded as won.
  */
  ['sổ cái kinh tế', 'node', ['tools/economy-ledger.mjs']],
  ['cửa sổ giấc ngủ', 'node', ['tools/sleep-window.mjs']],
  /*
    Runs `computeReadiness` for real. Every other assertion about that engine —
    in `training-card.mjs` and `health-source.mjs` — is a transcription of its
    constants, and a copy agrees with itself. This is the app's headline number
    and nothing had ever executed it.
  */
  ['điểm sẵn sàng', 'node', ['tools/readiness.mjs']],
  /*
    Two ways a readiness number said more than it knew. `getACWR(0, 0, …)`
    returns 0, so an account that had never logged a session stored exactly what
    somebody who trained a month and then rested a full week stored — opposite
    states, one value, and the missing one given a numeral. And the score itself
    carried no trace of its own thinness: a 72 built from sleep alone rendered
    identically to a 72 built from four dimensions, on the screen where somebody
    decides whether to train hard today.
  */
  ['độ tin cậy điểm sẵn sàng', 'node', ['tools/readiness-confidence.mjs']],
  /*
    And the window those four terms are measured against belongs to the DAY,
    not to whenever a rebuild happened to run. `recomputeDailyLog` built its
    seven- and twenty-eight-day windows from `new Date()` and left them open at
    the top, so rebuilding a day twelve days old scored it against the six days
    that came AFTER it: a heavy current week turned that day from 55 · yellow
    into 48 · red with a stored instruction to do recovery work only, while
    every row belonging to the day was byte-identical. The product answer is
    that readiness is day-owned, and this executes that boundary — including a
    build with the old windows deliberately restored, to watch the rule go red.
  */
  ['neo cửa sổ điểm sẵn sàng', 'node', ['tools/readiness-anchor.mjs']],
  /*
    `docs/fitness-scores.md` says, for every number the app shows, what it is
    made of and what it does when the data is missing. Written down those are
    assertions, and a document is the one place here where an assertion has
    never had to be true — a threshold moves in code and the prose goes on
    describing the old behaviour to whoever reads it next. This pulls every
    figure back out of the document and compares it to the value in use.
  */
  ['tài liệu chỉ số', 'node', ['tools/score-doc.mjs']],
  /*
    Sign-out used to clear one of seventeen stored keys. The one that mattered
    most was invisible: a leftover reminder-plan signature makes the scheduler
    exit early, so the *next* account never gets a single notification while
    every switch still reads as on. Nothing about a leftover preference looks
    wrong, which is why this has to be a list somebody maintains rather than a
    thing anybody would notice.
  */
  ['đăng xuất sạch', 'node', ['tools/signed-out.mjs']],
  ['vòng đời tài khoản', 'node', ['tools/auth-lifecycle.mjs']],
  /*
    invalidateQueries is a filter, so matching nothing is indistinguishable
    from success — no error, no warning, no return value anybody reads. A key
    naming the table instead of the query therefore refreshes nothing and looks
    exactly like a slow network. Two of them had shipped.
  */
  ['khoá invalidate', 'node', ['tools/invalidate-keys.mjs']],
  /*
    A runtime import cycle is the bug that works until it does not: every use
    sits inside a function body, so the modules finish loading before anything
    calls — right up until one module-scope call anywhere in the loop, which
    throws at startup on the slowest device with a stack naming none of the
    files involved. Checks the direction too, since a layer reaching upwards is
    what produces the cycles.
  */
  ['tầng import', 'node', ['tools/layering.mjs']],
  /*
    `confirmWrite` hỏi lại một cột để biết lệnh ghi có chạm dòng nào; PostgREST
    biến nó thành RETURNING, và một cột không có thật là 42703. Bốn bảng cộng
    đồng khoá bằng một cặp cột và không có `id` — Bỏ thích / Bỏ lưu / Bỏ theo dõi
    / Rời thử thách hỏng mọi lần trên server thật mà không gì trong kho này thấy.
  */
  ['cột confirmWrite', 'node', ['tools/confirm-write-cols.mjs']],
  /* …và mọi `.select('…')` viết tay còn lại (#36): cùng một lỗi 42703, ở đọc,
     `insert(…).select('id')` và `update(…).select(…)`. */
  ['cột select', 'node', ['tools/select-cols.mjs']],
  /*
    Two shapes that only misbehave in a corner: a challenge measuring a literal
    while its own label promises "your target", and a week-start expression
    that is right six days out of seven and wrong on Sunday — the day people sit
    down to review their week, and fixed again by Monday morning.
  */
  ['mục tiêu tuần', 'node', ['tools/weekly-targets.mjs']],
  /*
    A table nobody uses does not fail — it accumulates. Two were queried on
    every Today open with nothing ever writing to them, and one of those sat in
    todayKeys so every write in the app refetched an empty table. Same shape as
    linked.mjs: unused must be named, with a reason, somewhere a person edits
    on purpose.
  */
  ['bảng chết', 'node', ['tools/dead-schema.mjs']],
  /*
    Ba bước cuối cùng canh TÀI LIỆU, và chúng ở cạnh nhau vì cùng một lý do.

    Mọi luật phía trên hỏi mã có đúng không. Nhưng thứ người tiếp theo đọc trước
    khi đọc mã là mấy trang trong `docs/`, và một trang thì chưa bao giờ phải
    đúng: không gì biên dịch nó, không gì chạy nó. Rà 09/14 tìm được bảy lời giải
    thích sai ở đó, và sáu trong bảy đã sai từ trước — chúng chỉ chờ đủ lâu để
    khoảng cách lộ ra.

      số bước       cổng có bao nhiêu bước, hỏi thẳng `STEPS.length` ngay dưới
      đầu vào SS    một đầu vào chỉ được kể tên nếu có thứ thật sự cấp nó
      điều kiện sổ  chạy lại đúng lệnh mà một mục "cấm sửa" tự dặn phải chạy
  */
  /*
    Thẻ Bước đi được thêm một thanh tiến độ, và cách hiển nhiên để làm nó —
    chép thanh macro ngay trên trong cùng tệp — vẽ ra một cái rãnh 1,000:1 trên
    mặt thẻ sáng. `m.inset.track` có nghĩa là "mặt thẻ lộ lại qua chỗ LÕM", nên
    nó đúng trong một ô lõm và vô hình ngay trên mặt thẻ: cùng cái bẫy
    `Material.onPage` đã sinh ra để gỡ, lần này ở vai cái rãnh.
  */
  ['thẻ Bước đi', 'node', ['tools/bar-track.mjs']],
  /*
    Bảng tint THỨ TÁM. Bảy bảng kia chuyển sang khoá bảng màu từ đợt GĐ1;
    `GLYPH_TINT` bị bỏ sót và giữ hai mã màu neon của bản tối cho mỗi glyph, nên
    trên kính trắng 16/20 glyph dưới sàn 3:1 và `arrow`/`chevron`/`plus` bắt đầu
    từ đúng #ffffff. `liquid-glass.tsx` đã ghi lại một nửa lỗi ấy và cố ý để lại
    nửa còn lại ở "những dấu nhỏ"; đây là nửa còn lại.
  */
  ['màu glyph', 'node', ['tools/glyph-theme.mjs']],
  ['số bước', 'node', ['tools/gate-count.mjs']],
  ['đầu vào SS', 'node', ['tools/readiness-inputs.mjs']],
  ['điều kiện sổ', 'node', ['tools/ledger-live.mjs']],
  /*
    Thẻ cân nặng nay KHÔNG ghi — "tắt cái nút ghi đi không cho ghi nữa vì đã
    nằm ở todo rồi". Luật canh hai chiều hỏng ngược nhau: ai đó thấy một thẻ
    cân nặng không bấm được, tưởng là thiếu sót, và gắn lại một `onPress` (đi
    ngược yêu cầu tường minh); hoặc `TodoCard` thôi dựng `<WeightEntry>` và màn
    Hôm nay hết chỗ ghi cân nặng — mà không màn hình nào báo lỗi, vì không có
    gì hỏng.
  */
  ['thẻ cân nặng', 'node', ['tools/weight-card.mjs']],
  /*
    Cờ TEST_* (dev-flags.ts) bật là bản release tặng miễn phí toàn bộ nội dung
    trả phí: shop miễn phí, mascot mở hết, celebration bị nuốt. Gate chỉ CHẶN
    ở chế độ release (ASCND_RELEASE=1); trên dev nó chỉ liệt kê và luôn xanh,
    vì live.mjs và các cổng kinh tế đo với cờ bật — tắt cờ là quyết định của
    chủ dự án, không phải của cổng.
  */
  ['cờ release', 'node', ['tools/release-flags.mjs']],
  /*
    Ô nhập số nối thẳng onChangeText vào state: "00040"/"000005" đã bị chụp
    thật, và máy tiếng Việt gõ 71,5 thì parseFloat đọc thành 71. Mọi ô số qua
    decText/intText (src/lib/number-input.ts); ba ngoại lệ có chủ ý (reps
    "45s", water, stepper) ghi lý do trong ALLOWLIST của gate.
  */
  ['ô nhập số', 'node', ['tools/number-input.mjs']],
  /*
    Module-scope state giữ dữ liệu người dùng mà quên đăng ký
    onUserScopedReset thì sống qua đăng xuất: B nhìn thấy số của A (lỗi thật
    đã chạy ra số ở user-scoped-reset.ts). Store mới phải đăng ký hoặc ghi lý
    do vào NOT_USER_DATA của gate.
  */
  ['store theo user', 'node', ['tools/user-scoped-stores.mjs']],
  /*
    "Ký hỏng không ném" (#53): signer ném/reject/trả error thì mọi ô thư viện
    ảnh vẫn có mặt với chính đường dẫn làm signedUrl — một lần ký hỏng không
    được làm cả thư viện "không đọc được".
  */
  ['ký ảnh', 'node', ['tools/photo-sign.mjs']],
  /*
    profiles.allergies chỉ chứa .value của COMMON_ALLERGIES: onboarding cũ
    từng lưu chuỗi hiển thị ("Hải sản" vs "Shellfish") làm AI gợi ý món lệch
    theo ngôn ngữ. Gate cấm mọi setAllergies/payload ghi từ .label.
  */
  ['dị ứng', 'node', ['tools/allergy-values.mjs']],
  /*
    Đổi đơn vị đi-về phải đúng: round-trip cho mọi converter + spot-check
    hằng số vật lý (round-trip tự nhất quán ngay cả khi hằng số sai, nên
    hằng số phải có assert riêng).
  */
  ['đơn vị', 'node', ['tools/units.mjs']],
  /*
    timeAgo: bốn chuỗi nCm* là hợp đồng — MinAgo/HourAgo/DayAgo phải chứa
    {n} (không thì feed hiện thiếu số), JustNow không được chứa. Chạy thật
    qua biên 7/8 ngày, tương lai, ISO hỏng.
  */
  ['time-ago', 'node', ['tools/time-ago.mjs']],
  /*
    Key i18n mới phải có prefix chủ sở hữu (nPg/nRc/nCx) hoặc vào allowlist
    dùng chung — không prefix thì key của A đè key của B mà không ai hay.
    1270 key cũ chốt hiện trạng trong tools/i18n-shared-keys.json.
  */
  ['namespace i18n', 'node', ['tools/i18n-namespaces.mjs']],
  /*
    Ghim khoá phiên bản chiều cao widget (mirror cache-shape): đổi hình dạng
    thứ được persist mà không bump STORAGE_KEY thì số cũ đội lốt số mới qua
    cập nhật app.
  */
  ['phiên bản widget', 'node', ['tools/widget-height-version.mjs']],
  /*
    Preset nước: mỗi đơn vị một bộ số tròn được chọn (250ml là 8.45oz — không
    ai bấm số lẻ), không vế nào là bản quy đổi của vế kia, không hardcode ở
    call-site — mọi chỗ qua waterQuickAmounts.
  */
  ['preset nước', 'node', ['tools/water-presets.mjs']],
  /*
    C-43 (#484): contract History/Builder — fields C-28/C-37 khớp APIs A21/A22,
    mọi mismatch có adapter tường minh. `--live` đối chiếu lại 4 branch thật.
  */
  ['contract handoff C43', 'node', ['tools/contract-handoff.mjs']],
  /*
    Golden vectors: mỗi tệp spec/vectors/*.json phải đăng ký runner trong
    runners.json — vector không runner là vector không ai chạy (#328).
  */
  ['vector runners', 'node', ['../spec/vectors/check-runners.mjs']],
  /*
    #529: bước trên chỉ kiểm mỗi vector có runner ĐĂNG KÝ — không bước CI nào
    CHẠY các runner JS, nên một runner đỏ (RN đổi luật, vector sửa tay, lib
    chép lệch) vẫn để cổng xanh. Bước này chạy mọi `run*.mjs` + divergence-check
    và đỏ khi một cái thoát khác 0, treo, hoặc nằm đó mà không ai đăng ký. Phá
    thử: sửa expected TC-1a → đỏ; đổi `permanentFailure` của offline-write.ts
    RN → đỏ ở OB-1c. Bước thứ hai: bộ chạy phải đỏ trên một thế giới hỏng.
  */
  ['vector runners JS chạy thật', 'node', ['../spec/vectors/run-all.mjs']],
  ['vector runners JS — bộ chạy bắt runner hỏng', 'node', ['../spec/vectors/run-all.mjs', '--self-test']],
  /*
    Chuỗi người dùng thấy trong app iOS native phải đi qua Localizable.xcstrings
    (#523 P3). Tool của #340 đã về 0 hit nhưng chưa nằm trong cổng: một
    `Text("…")` cứng mới lọt vào thì không ai thấy cho tới khi người Việt mở
    app ra thấy tiếng Anh. Bản DEBUG (`#if DEBUG`) và #Preview được bỏ qua.
  */
  ['chuỗi iOS native qua xcstrings', 'node', ['../apps/ios/tools/native-i18n-forensic.mjs']],
  /*
    #266: hàng `daily_logs` (readiness, ACWR, dinh dưỡng, giấc ngủ) mà app iOS
    native ghi phải giống từng cột hàng RN ghi — hai app, một bảng. Golden của
    `DailyLogGoldenTests` là output của CHÍNH `recomputeDailyLog` RN chạy trên
    Supabase giả ở sáu múi giờ. Bước này sinh lại nó từ `native/src/lib` và so
    từng byte: RN đổi luật mà Swift chưa port lại thì đỏ ở đây.
  */
  ['daily_logs golden = mã RN', 'sh', ['../apps/ios/tools/daily-log-golden/verify.sh']],
  /*
    #66 (Apple Health): app iOS native gom giấc ngủ đêm qua, sinh trắc mới
    nhất, buổi tập từ đồng hồ và bước theo ngày rồi ghi vào CÙNG các bảng app
    RN ghi. Golden của `HealthGoldenTests` là output của CHÍNH `health.ts` RN
    chạy trên HealthKit giả ở sáu múi giờ; bước này sinh lại và so từng byte.
  */
  ['Apple Health golden = mã RN', 'sh', ['../apps/ios/tools/health-golden/verify.sh']],
  /*
    Plural trong String Catalog phải nhắc tới con số (#527). Xcode từ chối
    `variations.plural` mà dạng `other` không có số ("ngày", "days") — nhưng
    chỉ ở `xcodebuild` trên macOS (run 37648967552, widget). Bước thứ nhất quét
    mọi `.xcstrings` của apps/ios; bước thứ hai là bằng chứng nó bắt đúng lỗi
    ấy: fixture lấy nguyên từ commit lỗi phải đỏ, bản sửa phải xanh.
  */
  ['plural xcstrings nhắc tới con số', 'node', ['../apps/ios/tools/native-xcstrings-plural.mjs']],
  ['plural xcstrings — fixture lỗi widget phải đỏ', 'node', ['../apps/ios/tools/native-xcstrings-plural.mjs', '--self-test']],
  /*
    #533 (1.7): đổi ngôn ngữ trong app chỉ đi qua overload che
    `String(localized:)` của ASCNDCore — Foundation một mình KHÔNG nghe lựa
    chọn trong app (đo trên Foundation thật). Một chỗ gọi thêm `table:` /
    `locale:` / `comment:`, hay `NSLocalizedString` / `LocalizedStringResource`
    dựng tay, rơi về ngôn ngữ máy mà không test nào đỏ. Bước thứ hai: fixture
    của từng dạng ấy phải đỏ, dạng đúng phải xanh.
  */
  ['tra chữ qua overload ngôn ngữ', 'node', ['../apps/ios/tools/native-l10n-override.mjs']],
  ['tra chữ — fixture dạng rơi về Foundation phải đỏ', 'node', ['../apps/ios/tools/native-l10n-override.mjs', '--self-test']],
  /*
    #527 (A): target app không gọi API `internal` của package. Package test
    (`@testable`) thấy mọi thứ, app thì không — `MealDiary.jsNumber` (7787d4b1)
    và `ReadinessEngine.jsString` (303de22b) qua core-linux rồi chỉ đỏ ở
    `xcodebuild` của app-macos, sau ~10 phút. Bước hai: fixture từng dạng
    (thành viên, lồng kiểu, nội suy chuỗi, kiểu internal) phải đỏ.
  */
  ['app không gọi API internal của package', 'node', ['../apps/ios/tools/native-internal-api.mjs']],
  ['API internal — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-internal-api.mjs', '--self-test']],
  /*
    #527 (A): hợp đồng của `XcstringsTests` (đủ en/vi/es; mỗi localization có
    `stringUnit` dịch xong; khoá `area.name`) chạy trước Swift. Plural
    `variations` không có `stringUnit` đã đỏ hai lần chỉ ở core-linux
    (52711d8f, 321550ac) trong khi `native-xcstrings-plural` xanh.
  */
  ['xcstrings đúng hợp đồng XcstringsTests', 'node', ['../apps/ios/tools/native-xcstrings-contract.mjs']],
  ['xcstrings — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-xcstrings-contract.mjs', '--self-test']],
  /*
    20/11 (Kiệt: tách nội dung chế độ hướng dẫn 3D thành tệp độc lập): mỗi bài là lõi
    `<bài>_demo.json` + các khối mẹo / nhịp / lỗi sai, chữ en/es/vi đi cùng khối (không còn
    trong Localizable.xcstrings). Bước một: mục lục, mã băm, đủ ngôn ngữ, nhịp hợp lệ, tệp 3D có
    thật. Bước hai: từng dạng lỗi phải đỏ. Bước ba: tệp trong app đúng là thứ Motion Lab xuất ra
    (`export_app_demos.py --check`, không cần Blender) — sửa tay tệp app mà không sửa nguồn thì đỏ.
  */
  ['nội dung 3D: khối độc lập đúng hợp đồng', 'node', ['../apps/ios/tools/demo3d-content.mjs']],
  ['nội dung 3D — fixture từng lỗi phải đỏ', 'node', ['../apps/ios/tools/demo3d-content.mjs', '--self-test']],
  ['nội dung 3D app khớp Motion Lab', 'python3', ['../artifacts/exercise-visual-system/pipeline/export_app_demos.py', '--check']],
  /*
    #527 (A): key path truyền cho hàm `rethrows` ở cấp ngoài cùng của
    `#expect` / `#require` làm HỎNG CẢ target test (1af90ebb, b2c58c57) —
    không test nào chạy. Luật hẹp, vùng mù ghi trong đầu tệp.
  */
  ['#expect không truyền key path cho hàm rethrows', 'node', ['../apps/ios/tools/native-expect-keypath.mjs']],
  ['#expect key path — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-expect-keypath.mjs', '--self-test']],
  /*
    #527 (Maestro E2E): chế độ UI test (máy chủ Supabase giả + phiên giả,
    `-uiTestFakeBackend`) chỉ ở bản Debug — mọi tệp `ASCND/App/UITest/` là một
    khối `#if DEBUG`, mọi chỗ dùng ở ngoài nằm trong `#if DEBUG`. Workflow
    `ios-release-gate.yml` kiểm lần hai trên tệp nhị phân Release (E2E Maestro đã bỏ 03/12).
  */
  ['chế độ UI test chỉ ở bản Debug', 'node', ['../apps/ios/tools/native-uitest-mode.mjs']],
  ['chế độ UI test — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-uitest-mode.mjs', '--self-test']],
  /*
    #386 (04/11/2026): Giảm chuyển động ở app iOS. Mọi `.animation`, `withAnimation`,
    `TimelineView(.animation)` tính tới `reduceMotion` (tại chỗ, hay qua một tên
    tính từ nó), hay mang dấu `// reduce-motion: <lý do>` cho chỗ chỉ còn mờ dần.
    Bản đầu nằm ngoài cổng vì đỏ sẵn: 15/19 chỗ nó báo là oan, nên 4 chỗ thật
    không ai thấy. Vùng mù ghi trong đầu tệp.
  */
  ['Giảm chuyển động ở app iOS', 'node', ['../apps/ios/tools/native-motion-audit.mjs']],
  ['Giảm chuyển động — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-motion-audit.mjs', '--self-test']],
  /*
    22/12/2026: trang iOS đọc dữ liệu bằng `.loadTask`, không phải `.task`. SwiftUI huỷ `.task` khi rời màn, lượt
    đọc hỏng theo và trang kẹt "Không tải được" tới khi bấm Thử lại (thấy ở Hôm nay, Huy chương với mạng chậm).
  */
  ['trang iOS đọc dữ liệu bằng loadTask', 'node', ['../apps/ios/tools/native-load-task.mjs']],
  ['loadTask — fixture từng dạng phải đỏ', 'node', ['../apps/ios/tools/native-load-task.mjs', '--self-test']],
  /*
    #527 (Kiệt 27/10): câu AI viết nước theo đơn vị người dùng (oz / ml). Chạy
    `_shared/water.ts` thật (Node bỏ kiểu TS) và kiểm hai hàm + app gửi `waterUnit`.
  */
  ['AI viết nước theo đơn vị người dùng', 'node', ['--experimental-strip-types', '../apps/ios/tools/native-ai-water-unit.mjs']],
  /*
    Kiệt 28/10: Coach nói progressive overload theo mức tạ từng bài (buổi gần
    nhất so với buổi trước), không chỉ tổng khối lượng. Chạy thật
    `_shared/progress.ts` và kiểm ai-coach gửi + dặn dùng nó.
  */
  ['AI trả lời mức tạ từng bài', 'node', ['--experimental-strip-types', '../apps/ios/tools/native-ai-exercise-progress.mjs']],
  /*
    #802 (04/11): tên + mô tả huy chương của app chép máy từ `AWARD_TEXT` của RN
    (`apps/ios/tools/award-text/gen.mjs`). Bước kiểm này trước đây không chạy ở đâu nên tệp
    lệch RN mà không ai biết (tên sửa tay). Chỗ cố ý khác RN nay nằm trong bảng ngoại lệ của gen.mjs.
  */
  ['tên huy chương khớp RN (trừ ngoại lệ có ghi)', 'node', ['--experimental-strip-types', '../apps/ios/tools/award-text/gen.mjs', '--check']],
  /*
    Giấy phép bên thứ ba (28/12, trước phát hành): MIT / BSD / Apache đòi kèm nguyên văn giấy phép
    trong bản app. Package mới vào app (project.yml hay Package.resolved) mà chưa có trong
    `third-party-notices.json` thì đỏ ở đây; sinh lại bằng `apps/ios/tools/third-party-notices/gen.mjs`.
  */
  ['giấy phép bên thứ ba đủ mọi package vào app', 'node', ['../apps/ios/tools/third-party-notices/gen.mjs', '--check']],
  /*
    #527 Phase 1 · 1.11: trạng thái mạng ba nhánh của app iOS native phải đổi
    ở đúng các mốc RN đổi. Golden của `NetStatusGoldenTests` là output của
    CHÍNH `net-status.ts` chạy trên đồng hồ ảo (sàn 600 ms, nhịp dò 250 ms, trần
    12 s). Bước này sinh lại nó từ `native/src/lib` và so từng byte: RN đổi luật
    mà Swift chưa port lại thì đỏ ở đây.
  */
  ['trạng thái mạng golden = mã RN', 'sh', ['../apps/ios/tools/net-status-golden/verify.sh']],
  /*
    #527 Phase 3: nước uống của app iOS native. Golden của `WaterGoldenTests` là
    output của CHÍNH `units.ts`, `water-scale.ts`, `water-presets.ts` (+ các
    biểu thức hiển thị của `water.tsx` / `water-chart.tsx`, gồm `toFixed` nửa
    làm tròn lên). RN đổi luật mà Swift chưa port lại thì đỏ ở đây.
  */
  ['nước uống golden = mã RN', 'sh', ['../apps/ios/tools/water-golden/verify.sh']],
  /*
    #527 (27/12): web đọc logo, mốc hạng, văn bản pháp lý thẳng từ mã nguồn app. Đổi ở app mà web
    không dựng được nữa, link chết, lọt script viết liền hay nhắc tính năng đang ẩn thì đỏ ở đây.
  */
  ['trang web dựng được, link và bảo mật ổn', 'node', ['../apps/site/tools/check.mjs', '--build']],
];

/*
  Cổng này có bao nhiêu bước — hỏi chính mảng trên.

  Hai trang tài liệu ghi con số ấy ra bằng chữ ở sáu câu, và nó đã sai HAI lần:
  lần đầu `quality-gate.yml` ghi 211 khi cổng đã 215 (sửa 09/09), lần thứ hai
  bảng cổng của `AUDIT_STATE.md` ghi 215 khi cổng đã 241.

  `tools/gate-count.mjs` giữ sáu chỗ ấy khớp, và nó phải đọc con số ở ĐÂY chứ
  không được đếm lại bằng một bộ phân tích thứ hai. Hai bộ đếm là hai thứ trôi
  khỏi nhau, và cái trôi sẽ là cái không ai chạy.
*/
if (process.env.GATE_COUNT_ONLY) {
  console.log(STEPS.length);
  process.exit(0);
}

let failed = 0;
for (const [label, cmd, args] of STEPS) {
  process.stdout.write(`${label.padEnd(14)} `);
  try {
    const out = execFileSync(cmd, args, { cwd: NATIVE, env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
    // the last line each of these prints is its verdict
    const last = out.trim().split('\n').filter(Boolean).pop() ?? '';
    console.log(`OK   ${last.trim()}`);
  } catch (e) {
    failed++;
    console.log('HỎNG');
    console.log((e.stdout ?? '') + (e.stderr ?? ''));
  }
}

console.log(failed === 0 ? '\ntất cả đều xanh' : `\n${failed}/${STEPS.length} bước hỏng`);
process.exit(failed === 0 ? 0 : 1);
