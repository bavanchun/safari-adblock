---
phase: 3
title: "App macOS + 1 content blocker, chặn thật trong Safari"
status: completed
priority: P1
effort: "2d"
dependencies: [2]
---

# Phase 3: App macOS + 1 content blocker

## Goal

App `SafariAdblock` tải EasyList + EasyPrivacy, gọi Rust đổi luật, ghi JSON vào App Group, nạp lại `ContentBlocker1`; trang thử bị chặn quảng cáo trong Safari. Đóng giai đoạn 3.

## Files

- Create: `apple/project.yml`, `apple/Local.xcconfig.example`, `apple/App/` (`SafariAdblockApp.swift`, `ContentView.swift`, `Info.plist`, `SafariAdblock.entitlements`), `apple/ContentBlocker1/` (`ContentBlockerRequestHandler.swift`, `Info.plist`, entitlements), `apple/Kit/` (Swift package `SafariAdblockKit`: `AppGroup.swift`, `ListFetcher.swift`, `RulesPipeline.swift`, `BlockerStore.swift`, `Reloader.swift`, tests), `scripts/build-app.sh`, `testpages/` (trang thử + `serve.py`)
- Modify: `.gitignore` (`apple/Local.xcconfig`, `apple/*.xcodeproj`, `build/`), `docs/README.md`

## Steps

1. **Chứng minh ký + App Group trước (spike, ≤ 2 h):** `project.yml` tối thiểu (app + `ContentBlocker1`, macOS 14, Apple Development tự động, `DEVELOPMENT_TEAM` lấy từ `apple/Local.xcconfig`; lấy Team ID từ trường OU của chứng chỉ bằng `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`, KHÔNG in ra hội thoại, ghi thẳng vào file gitignore). Entitlement `com.apple.security.application-groups = $(TeamIdentifierPrefix)io.github.bavanchun.safariadblock`, sandbox bật cho cả hai. App ghi 1 file vào group container, extension đọc được. Không được thì theo Failure Protocol.
2. Kiểm placeholder: `ValidateRules.swift` với `[]` và với luật no-op `{"trigger":{"url-filter":"^https?://safari-adblock\\.invalid/"},"action":{"type":"block"}}`. Chọn cái WebKit nhận; ghi vào `docs/README.md`.
3. `SafariAdblockKit` (package dùng chung, không phụ thuộc AppKit):
   - `AppGroup`: đọc group id từ Info.plist (`SAAppGroupIdentifier = $(TeamIdentifierPrefix)…`), thư mục `base/`, `active/`, `lists/`, `status.json`.
   - `ListFetcher`: tải 2 URL https cố định, kiểm header `[Adblock Plus` và số dòng tối thiểu (lấy ngưỡng từ `scripts/fetch-lists.sh`), timeout.
   - `RulesPipeline`: gọi `convert` (nền, không trên main thread), ghi `base/blocker-N.json` + `skipped.json` + `report.json` nguyên tử.
   - `BlockerStore`: bản này `active` = `base` (assembler thêm ở phase 5).
   - `Reloader`: `SFContentBlockerManager.reloadContentBlocker(withIdentifier:)` dạng async; lỗi thì khôi phục file trước, báo lỗi.
4. `ContentBlocker1`: `NSExtensionRequestHandling` trả `NSItemProvider(contentsOf: active/blocker-1.json)`; file thiếu thì trả placeholder bundled.
5. App: cửa sổ SwiftUI tối thiểu (trạng thái, nút "Cập nhật ngay"). Chế độ dòng lệnh `--update-now --exit [--max-rules N]` theo quyết định 9 trong plan.md.
6. `scripts/build-app.sh`: `build-xcframework.sh` → `xcodegen generate --spec apple/project.yml` → `xcodebuild -scheme SafariAdblock -configuration Release build` → copy vào `~/Applications/SafariAdblock.app` (gỡ bản cũ, `pluginkit -m -v | grep safariadblock` chỉ còn 1 đường dẫn).
7. Trang thử `testpages/`: `serve.py` (Python stdlib, cổng cố định 8765, nhận `POST /result` ghi `testpages/results/*.json`, gitignore). `blocking.html` tải K tài nguyên từ host khớp luật `||host^` thật trong danh sách đã ghim + K phần tử có class/id khớp luật ẩn chung; đếm `onerror`/`onload` và `getComputedStyle(...).display`, POST kết quả. `scripts/pick-test-targets.py` chọn host/selector từ `lists/` theo thứ tự cố định để chắc chúng khớp luật; ghi `testpages/targets.json` (chỉ hostname/selector, không chép danh sách).
8. Kiểm thật trong Safari (computer-use): bật Develop menu, Allow Unsigned Extensions, bật `SafariAdblock` content blocker. Chạy `~/Applications/SafariAdblock.app/Contents/MacOS/SafariAdblock --update-now --exit` thoát 0. Mở `open -a Safari http://127.0.0.1:8765/blocking.html`, đọc kết quả POST, chụp màn hình lưu `build/evidence/` (không commit).
9. Test: XCTest cho `SafariAdblockKit` (fetch dùng `URLProtocol` stub cho lỗi header/cụt/timeout; pipeline với fixture thật), `xcodebuild test`.
10. Review, cổng thoát: merge main, push, journal "giai đoạn 3 xong". Dừng `serve.py` đã khởi chạy.

## Verification

- `ak host gate -- scripts/build-app.sh` thoát 0; `xcodebuild test` xanh; `swift test` trong `apple/Kit` xanh.
- `--update-now --exit` in JSON có `reload: ok` cho `ContentBlocker1`.
- Trang thử: ≥ 95% tài nguyên mục tiêu bị chặn, ≥ 95% phần tử mục tiêu bị ẩn; tắt extension thì gần 0% (đối chứng).

## Failure Protocol

- App Group/ký thất bại ở bước 1 (personal team bị từ chối entitlement, extension không đọc được container): dừng cook, báo người dùng bằng lỗi cụ thể và các lựa chọn (team trả phí; bỏ sandbox cho bản dev nếu Safari còn nhận; hướng khác). Không tự đổi kiến trúc.
- Safari không hiện extension: kiểm `pluginkit`, gỡ bản trùng, chạy app một lần, khởi động lại Safari; vẫn không được sau 2 lần thì hỏi người dùng.
