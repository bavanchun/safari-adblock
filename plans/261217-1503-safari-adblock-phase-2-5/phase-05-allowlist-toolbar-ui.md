---
phase: 5
title: "Allowlist, nút toolbar, giao diện SwiftUI, cổng thoát giai đoạn 4"
status: pending
priority: P1
effort: "2d"
dependencies: [4]
---

# Phase 5: Allowlist, nút toolbar, giao diện SwiftUI

## Goal

Cho phép quảng cáo trên một trang bằng nút toolbar Safari và trong app; màn hình bật tắt danh sách lọc, xem số luật, cập nhật tay. Đóng giai đoạn 4.

## Files

- Create: `apple/Toolbar/` (`SafariExtensionHandler.swift`, `PopoverView.swift`, `Info.plist`, entitlements, icon toolbar), `apple/Kit/Sources/.../Allowlist.swift`, `BlockerAssembler.swift`, `apple/App/SettingsViews/*.swift`
- Modify: `apple/project.yml`, `BlockerStore.swift`, `RulesPipeline.swift`, app UI, `docs/README.md`

## Steps

1. `Allowlist` (JSON trong App Group, khóa file khi ghi): tập domain chuẩn hóa (chữ thường, bỏ `www.` đầu, IDN → punycode qua `URLComponents`/`String(…).idna` có sẵn trong Foundation; từ chối IP rỗng, có ký tự lạ). Tối đa 1.000 domain.
2. `BlockerAssembler`: đọc `base/blocker-N.json` (mảng JSON), nối thêm mỗi domain `{"trigger":{"url-filter":".*","if-domain":["*<domain>"]},"action":{"type":"ignore-previous-rules"}}` vào CUỐI mọi file kể cả placeholder có luật thật; kiểm tổng ≤ 150.000; ghi `active/` theo thế hệ như phase 4 rồi nạp lại. Nối chuỗi JSON, không parse lại toàn bộ 135k luật nếu không cần (đo ở phase 6).
3. Pipeline sau khi đổi luật gọi assembler (thay `active = base`).
4. Toolbar (Safari App Extension): `toolbarItemClicked`/popover lấy URL trang hiện tại qua `SFSafariPage.getPropertiesWithCompletionHandler`, hiện domain + nút "Cho phép quảng cáo trên trang này"/"Chặn lại", gọi `Allowlist` + `BlockerAssembler` + `Reloader`, rồi reload tab. Badge/icon đổi theo trạng thái trang (`validateToolbarItem`).
5. App SwiftUI (cửa sổ chính + Settings):
   - Danh sách lọc: bật/tắt EasyList, EasyPrivacy; đổi thì chạy cập nhật.
   - Thống kê: số luật mỗi blocker, tổng, số luật bị bỏ + mở `skipped.json` trong Finder, thời điểm cập nhật cuối, lỗi cuối.
   - Nút "Cập nhật ngay" (tiến trình, khóa nút khi chạy).
   - Allowlist: danh sách domain, thêm/xóa.
   - Trạng thái bật của từng extension (`SFContentBlockerManager.getStateOfContentBlocker`, `SFSafariExtensionManager`) + nút mở Safari Settings (`SFSafariApplication.showPreferencesForExtension`).
   - Bật/tắt chạy khi đăng nhập.
6. Test: XCTest cho chuẩn hóa domain (IDN, `www.`, chữ hoa, rác), assembler (luật allowlist nằm cuối mọi file, tổng vượt 150.000 thì lỗi, file vẫn là JSON hợp lệ và qua `ValidateRules.swift`), allowlist đồng thời (2 tiến trình ghi).
7. Kiểm thật (computer-use + Safari): bật Toolbar extension; trên trang thử bấm nút cho phép → trang tải lại, tài nguyên quảng cáo tải được (kết quả POST ~0% chặn); bấm chặn lại → về ≥ 95%. Chụp màn hình UI app và popover vào `build/evidence/`.
8. Review (code-reviewer subagent) phase 4 + 5, sửa High trở lên. Cổng thoát giai đoạn 4: merge main, push, journal "giai đoạn 4 xong".

## Verification

- `xcodebuild test`, `swift test` (Kit), cargo test/clippy/fmt/deny, gitleaks sạch.
- Bảng tính năng mục 1 của đặc tả, mỗi dòng có bằng chứng: chặn mạng (trang thử), ẩn CSS (trang thử), tự cập nhật (log scheduler + lần chạy `unchanged`), allowlist (trang thử bật/tắt), màn hình (ảnh chụp).
- Mọi file `active/blocker-*.json` ≤ 150.000 luật, kể cả chế độ `--max-rules 50000` có allowlist.
