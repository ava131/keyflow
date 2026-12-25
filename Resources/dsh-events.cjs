'use strict'
// Read only complete, newly appended Zstd frames. Nothing in the log is executed.
const fs = require('node:fs')
const { zstdDecompressSync } = require('node:zlib')
if (!zstdDecompressSync) process.exit(2)
const [file, start, ...ids] = process.argv.slice(2)
const pending = new Set(ids)
const offset = Number(start)
const fd = fs.openSync(file, 'r')
const buffer = Buffer.alloc(Math.min(16 * 1024 * 1024, Math.max(0, fs.fstatSync(fd).size - offset)))
const n = fs.readSync(fd, buffer, 0, buffer.length, offset)
fs.closeSync(fd)

function frameEnd(i) {
  if (i + 5 > n || buffer.readUInt32LE(i) !== 0xfd2fb528) return 0
  const flag = buffer[i+4]
  const single = !!(flag & 32)
  let p = i + 5 + (single ? 0 : 1) + [0,1,2,4][flag & 3] + [single ? 1 : 0,2,4,8][flag >> 6]
  while (p + 3 <= n) {
    const block = buffer.readUIntLE(p,3)
    const kind = (block >> 1) & 3
    if (kind === 3) return 0
    p += 3 + (kind === 1 ? 1 : block >> 3)
    if (block & 1) return p + ((flag & 4) ? 4 : 0)
  }
  return 0
}
let pos = 0
const magic = Buffer.from([40,181,47,253])
for (;;) {
  const i = buffer.indexOf(magic, pos)
  if (i < 0) break
  const end = frameEnd(i)
  if (!end || end > n) break
  let frame
  try { frame = zstdDecompressSync(buffer.subarray(i,end), { maxOutputLength:32*1024*1024 }) }
  catch { pos = i + 4; continue }
  for (const line of frame.toString('utf8').split('\n')) {
    if (!line.includes('tool/call') && !line.includes('tool/result')) continue
    try {
      const {type, data, time} = JSON.parse(line)
      if (type === 'tool/call' && ['bash','shell','exec_command'].includes(data.name)) {
        const args = typeof data.arguments === 'string' ? JSON.parse(data.arguments) : data.arguments
        pending.add(data.callId)
        console.log(JSON.stringify({time, id:data.callId, command:args.command ?? args.cmd, cwd:args.cwd ?? args.workdir}))
      } else if (type === 'tool/result' && data.message?.toolCallId && pending.delete(data.message.toolCallId)) {
        const msg = data.message
        const body = typeof msg.content === 'string' ? msg.content : msg.content.map(x=>x.text ?? '').join('\n')
        console.log(JSON.stringify({time, id:msg.toolCallId, failed:!!msg.isError, exit:data.meta?.exitCode, output:body.slice(-65536)}))
      }
    } catch { /* skip unrecognized records */ }
  }
  pos = end
}
console.log(JSON.stringify({offset:offset + pos}))
