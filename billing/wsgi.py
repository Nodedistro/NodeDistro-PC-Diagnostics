import server
if not server.HOSTED:
    raise RuntimeError("Hosted staging mode is required.")
server.verify_account()
server.init()
application=server.app
