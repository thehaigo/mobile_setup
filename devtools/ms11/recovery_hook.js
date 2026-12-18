RecoveryDocument: {
  mounted() {
    this.doc = (window.msRecoveryDocument ||= Math.random().toString(36).slice(2))
    this.el.textContent = "Document: " + this.doc
    this.timer = setInterval(() => this.pollRecoveryControl(), 500)
  },
  destroyed() { clearInterval(this.timer) },
  async pollRecoveryControl() {
    if (this.polling || document.hidden || !window.liveSocket.isConnected() || !window.liveSocket.main?.isConnected()) return
    this.polling = true
    try {
      const {command} = await (await fetch("/baseline/recovery-control", {cache: "no-store"})).json()
      if (!command || window.msRecoveryLastCommand === command.id || !this.el.isConnected ||
          document.hidden || !window.liveSocket.main?.isConnected()) return
      window.msRecoveryLastCommand = command.id
      this.pushEvent("recovery_command", {id: command.id, doc: this.doc}, reply => {
        if (reply?.id === command.id && this.el.isConnected) {
          this.pushEvent("recovery_reply_seen", {id: reply.id})
        }
      })
    } catch {
      // A failed control fetch is retried on the next poll; a sent command is not replayed.
    } finally {
      this.polling = false
    }
  }
}
