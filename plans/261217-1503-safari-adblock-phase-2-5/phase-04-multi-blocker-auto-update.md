---
phase: 4
title: "Nhiều content blocker + tự cập nhật"
status: pending
priority: P1
effort: "2d"
dependencies: [3]
---

# Phase 4: Nhiều content blocker + tự cập nhật

## Goal

4 content blocker cố định nhận các file luật core chia ra; danh sách lọc tự tải theo lịch, chỉ đổi luật khi nội dung thay đổi, lỗi thì giữ bộ luật cũ.

## Context

Nhánh `feature/phase-4-features` từ main (phase 5 tiếp tục trên nhánh này).

## Files

- Create: `apple/ContentBlocker2/`, `apple/ContentBlocker3/`, `apple/ContentBlocker4/` (cùng handler, khác `SABlockerIndex` trong Info.plist), `apple/Kit/Sources/.../UpdateScheduler.swift`, `ListState.swift`
- Modify: `apple/project.yml`, `ContentBlockerRequestHandler.swift` (đọc index từ Info.plist, dùng chung 1 file nguồn), `RulesPipeline.swift`, `BlockerStore.swift`, `Reloader.swift`, app entry

## Steps

1. Handler dùng chung: 1 file Swift, mỗi target có `SABlockerIndex` 1…4; trả `active/blocker-<index>.json` hoặc placeholder.
2. Pipeline: `max_rules_per_blocker = 149_000`. Core trả K file: K ≤ 4 thì ghi file 1…K, file K+1…4 là placeholder; K > 4 thì thất bại, không chạm `active/`, ghi lỗi `too_many_blockers` vào `status.json`.
3. Ghi theo thế hệ: ghi cả bộ mới vào `active.staging/`, rename đổi chỗ với `active/`, rồi nạp lại 4 blocker; blocker nào lỗi thì đổi lại bộ cũ và nạp lại lần nữa. Một lần cập nhật hoặc thành công cả bộ, hoặc quay về bộ cũ.
4. `ListState` (JSON trong App Group): mỗi danh sách lưu URL, bật/tắt, ETag, Last-Modified, sha256, thời điểm kiểm/tải cuối, lỗi cuối.
5. `ListFetcher`: gửi `If-None-Match`/`If-Modified-Since`; 304 hoặc sha256 trùng thì bỏ qua đổi luật. Chỉ đổi luật khi ít nhất 1 danh sách đổi hoặc tập danh sách bật thay đổi.
6. `UpdateScheduler`: `NSBackgroundActivityScheduler` (`repeats`, interval 24 h, tolerance 1 h, QoS utility) + kiểm khi mở app nếu lần kiểm cuối > 24 h. Đăng ký login item `SMAppService.mainApp` (bật/tắt được trong UI ở phase 5). Không chạy 2 lần cập nhật song song (actor/khóa).
7. `--update-now --exit --max-rules 50000` dùng để kiểm chia nhiều file: phải ra 3 file, cả 3 nạp lại ok.
8. Test XCTest: 304 không đổi luật; sha trùng không đổi luật; header sai giữ luật cũ; K > 4 giữ luật cũ; nạp lại lỗi (giả lập bằng file JSON hỏng qua seam `Reloader` protocol) khôi phục bộ cũ; 2 lần cập nhật song song chỉ chạy 1.

## Verification

- `xcodebuild test` + `swift test` (Kit) xanh.
- `--update-now --exit --max-rules 50000`: JSON trạng thái báo 3 file, mỗi file ≤ 50.000 luật, 4 reload ok (file 4 placeholder). Trang thử vẫn đạt ngưỡng phase 3.
- Chạy `--update-now --exit` lần 2 ngay sau: trạng thái báo `unchanged` (304 hoặc sha trùng), không ghi lại `active/` (mtime không đổi).
- Bật 4 blocker trong Safari Settings (computer-use).
