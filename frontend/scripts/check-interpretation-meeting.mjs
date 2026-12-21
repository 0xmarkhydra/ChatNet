import { execFileSync } from 'node:child_process'
import { createInterface } from 'node:readline/promises'
import { stdin, stdout } from 'node:process'

const args = process.argv.slice(2)
if (args.length > 1 || (args.length && args[0] !== '--live')) {
  throw new Error('Usage: node frontend/scripts/check-interpretation-meeting.mjs [--live]')
}

execFileSync('npm', ['run', 'test:unit', '--', 'ambientLive.test.ts', 'ambientPlayback.test.ts',
  'LiveInterpretationModal.test.tsx', 'AmbientInterpretation.test.tsx'], {
  cwd: new URL('../', import.meta.url), stdio: 'inherit',
})
execFileSync('go', ['test', '-count=1', './cmd/call', '-run', '^Test(Interpretation|InterruptedSpeaker|ConfirmedDirection|Speaker)'], {
  cwd: new URL('../../backend/', import.meta.url), stdio: 'inherit',
})
console.log('PASS: Web + Go (mô phỏng). Chưa xác minh giọng thật.')
if (!args.length) {
  console.log('Thêm --live để chấm thủ công trên Web với ba người.')
  process.exit(0)
}

if (!stdin.isTTY) throw new Error('--live cần terminal tương tác')
console.log('Mở bản Web cần thử, chọn Việt – Trung, bật loa và bắt đầu phiên dịch. Đặt điện thoại giữa bàn.')
console.log('A và C: hai giọng nam khác nhau, nói tiếng Việt. B: giọng nữ, nói tiếng Trung.')
const checks = [
  'A: “Cho tôi một trà nóng.” Nghe tiếng Trung đúng ý, giữ giọng A?',
  'B: “请给我一杯冰水。” Nghe tiếng Việt xin một ly nước đá, giữ giọng B?',
  'C: “Tôi muốn một cà phê đen.” Nghe tiếng Trung đúng ý, giọng C khác A?',
  'A: “Trà của tôi không đường.” Giọng A vẫn giống lượt đầu, không lẫn C?',
  'A nói một câu dài. Khi máy đọc, B nói “等一下，我要换成热水。” Máy nhường lời và dịch đủ cả “chờ chút” lẫn “đổi sang nước nóng”?',
  'C nói tiếp: “Tính tiền giúp tôi.” Nghe đủ bản dịch tiếng Trung, đúng giọng C?',
  'Im lặng 10 giây sau khi máy đọc xong. Không phát sinh bản dịch từ tiếng loa?',
]
const terminal = createInterface({ input: stdin, output: stdout })
let passed = 0
process.exitCode = 1
try {
  for (const [i, check] of checks.entries()) {
    let answer
    do {
      answer = (await terminal.question(`${i + 1}. ${check} [y/n] `)).trim().toLowerCase()
    } while (answer !== 'y' && answer !== 'n')
    if (answer === 'y') passed++
    else console.error('FAIL:', check)
  }
  console.log(`Thử thủ công: ${passed}/${checks.length} đạt`)
  if (passed === checks.length) process.exitCode = 0
} finally {
  terminal.close()
}
