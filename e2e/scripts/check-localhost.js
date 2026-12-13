import net from "node:net"

const host = "127.0.0.1"
const port = 4000
const server = net.createServer()

server.once("error", error => {
  if (error.code === "EADDRINUSE") {
    console.error(`localhost:${port} はすでに使用中です。既存のPhoenixサーバーを停止してください。`)
  } else {
    console.error(`localhost:${port} を確認できませんでした: ${error.message}`)
  }

  process.exitCode = 1
})

server.listen(port, host, () => {
  server.close(error => {
    if (error) {
      console.error(`localhost:${port} の確認を終了できませんでした: ${error.message}`)
      process.exitCode = 1
    } else {
      console.log(`localhost:${port} は空いています。PlaywrightがPhoenixを起動します。`)
    }
  })
})
