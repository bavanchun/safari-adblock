---
phase: 6
title: "Đo, sửa chỗ chậm, báo cáo, cổng thoát giai đoạn 5"
status: pending
priority: P1
effort: "1.5d"
dependencies: [5]
---

# Phase 6: Đo, sửa chỗ chậm, báo cáo

## Goal

`docs/performance-report.md` có số đo tái lập được của app thật; chỗ nào vượt ngưỡng thì sửa hoặc ghi lý do. Đóng giai đoạn 5 và bản đầu.

## Context

Nhánh `feature/phase-5-measure` từ main. Không so sánh AdGuard (người dùng bỏ 2026-12-17); báo cáo ghi rõ điều này. Build Release, cài ở `~/Applications`.

## Files

- Create: `scripts/measure.sh`, `docs/performance-report.md`, `testpages/sites.txt` (10 trang thường)
- Modify: mã Swift/Rust ở chỗ cần sửa chậm, `docs/README.md` (link báo cáo)

## Ngưỡng

| Chỉ số | Ngưỡng |
|--------|--------|
| Đổi luật trong app (FFI, 2 danh sách) | ≤ 1 s trung vị |
| Ghép allowlist + ghi `active/` | ≤ 300 ms |
| Safari nạp lại cả 4 blocker | ≤ 10 s trung vị |
| Bộ nhớ app khi rảnh | ≤ 60 MB footprint |
| Bộ nhớ đỉnh khi cập nhật | ≤ 300 MB footprint |
| Chặn tài nguyên mục tiêu trên trang thử | ≥ 95% |
| Ẩn phần tử mục tiêu trên trang thử | ≥ 95% |
| Trang thường bị vỡ | 0/10 (vỡ = nội dung chính không hiện hoặc không dùng được) |

## Steps

1. Thêm đo trong app (signpost + trường thời gian trong `status.json`): tải, đổi luật, ghép, ghi, nạp lại từng blocker.
2. `scripts/measure.sh`: chạy `--update-now --exit` 5 lần (lần 1 nguội: đã xóa `active/` và ETag; 4 lần sau ép đổi luật bằng cờ `--force`), gom trung vị/min/max; bộ nhớ bằng `/usr/bin/footprint` (hoặc `vmmap --summary`) lúc rảnh (app mở 60 s) và đỉnh (lấy mẫu mỗi 100 ms khi cập nhật); in bảng Markdown.
3. Tỉ lệ chặn: `serve.py` + `blocking.html` 5 lần với extension bật, 1 lần tắt làm đối chứng (computer-use bật/tắt). Thêm 1 trang kiểm tra chặn quảng cáo công khai (vd. `https://d3ward.github.io/toolz/adblock.html`) chụp màn hình điểm số, ghi là tham khảo.
4. Trang thường: mở lần lượt 10 trang trong `sites.txt` (wikipedia.org, github.com, apple.com, news.ycombinator.com, vnexpress.net, youtube.com, stackoverflow.com, reddit.com, bbc.com, amazon.com), chờ tải, chụp màn hình, đánh giá vỡ/không vỡ có ghi chú. Trang vỡ: tìm luật gây ra (tắt từng blocker, rồi chia đôi), ghi vào báo cáo; nếu lỗi do code mình (vd. thứ tự ghép, chuẩn hóa) thì sửa.
5. Chỉ số vượt ngưỡng: đo profile (Instruments Time Profiler / `cargo flamegraph` cho Rust), sửa nguyên nhân, đo lại. Không hạ ngưỡng để qua; không sửa được trong phase thì ghi lý do + số đo.
6. `docs/performance-report.md`: máy, phiên bản macOS/Safari/WebKit, snapshot danh sách (sha256), phương pháp, bảng số, kết quả trang thường, ảnh chụp không commit (chỉ mô tả), giới hạn đã biết (`$popup`, `#@#`, `$document`, trailer first-party, chưa so AdGuard).
7. Review, cổng thoát giai đoạn 5: merge main, push, journal "giai đoạn 5 xong". Dừng mọi tiến trình đã khởi chạy (`serve.py`, app nếu cook mở). Cập nhật plan status = done, đồng bộ bản sao plan trong repo.

## Verification

- `scripts/measure.sh` chạy lại ra số trong ±20% so với báo cáo.
- Mọi ngưỡng trong bảng đạt, hoặc có dòng "chưa đạt" kèm nguyên nhân đã đo.
- Toàn bộ test (cargo, swift, xcodebuild) + clippy/fmt/deny/gitleaks sạch trên main sau merge.
