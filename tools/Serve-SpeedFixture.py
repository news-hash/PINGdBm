from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import time
class H(BaseHTTPRequestHandler):
 def log_message(self,*a): pass
 def reply(self, body):
  self.send_response(200);self.send_header('Content-Length',str(len(body)));self.end_headers();self.wfile.write(body)
 def do_GET(self):
  if self.path=='/igddesc.xml':
   self.reply(b'<root><device><serviceList><service><serviceType>urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1</serviceType><controlURL>/control</controlURL></service></serviceList></device></root>');return
  if self.path=='/stall':
   self.send_response(200);self.send_header('Content-Length','65536');self.end_headers();time.sleep(3);return
  slow=self.path=='/slow';size=256 if slow else 65536;count=400 if slow else 256;delay=.04 if slow else .064
  self.send_response(200);self.send_header('Content-Length',str(count*size));self.end_headers()
  try:
   for _ in range(count):self.wfile.write(b'x'*size);self.wfile.flush();time.sleep(delay)
  except (BrokenPipeError,ConnectionResetError):pass
 def do_POST(self):
  n=int(self.headers.get('Content-Length','0'))
  while n:
   b=self.rfile.read(min(n,65536));n-=len(b)
   if not b:break
   if self.path!='/control':time.sleep(.02)
  if self.path=='/control':
   self.reply(b'<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetAddonInfosResponse xmlns:u="urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1"><NewByteReceiveRate>1000000</NewByteReceiveRate><NewByteSendRate>8000</NewByteSendRate></u:GetAddonInfosResponse></s:Body></s:Envelope>')
  else:self.reply(b'OK')
if __name__=='__main__':
 server=ThreadingHTTPServer(('127.0.0.1',18762),H);server.daemon_threads=True;server.serve_forever()
