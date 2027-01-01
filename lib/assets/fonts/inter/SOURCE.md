# Inter Bold

The year-review share images are drawn with this file
(`app/services/stats/year_review_image.rb`). It is never served to browsers.

- Font: Inter Bold, static TrueType, unmodified
- Version: 4.1
- Source: <https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip>,
  member `extras/ttf/Inter-Bold.ttf`
- SHA-256 of `Inter-Bold.ttf`:
  `288316099b1e0a47a4716d159098005eef7c0066921f34e3200393dbdb01947f`
- SHA-256 of `Inter-4.1.zip`:
  `9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e`
- Licence: SIL Open Font License 1.1, `LICENSE.txt` beside this file
  (the release's own copy)

After replacing the file, regenerate the width table with the command at the
top of `script/generate-year-review-font-widths`, and update the checksum here
and in `spec/services/stats/year_review_image_spec.rb`.
