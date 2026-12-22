import io, requests
class RangeFile(io.RawIOBase):
    def __init__(self, url):
        self.url=url; self.s=requests.Session(); self.pos=0
        self.size=int(self.s.head(url,timeout=60).headers['Content-Length']); self.n=0; self.bytes=0
    def seekable(self): return True
    def readable(self): return True
    def tell(self): return self.pos
    def seek(self, off, whence=0):
        self.pos = off if whence==0 else self.pos+off if whence==1 else self.size+off; return self.pos
    def readinto(self, b):
        n=min(len(b), self.size-self.pos)
        if n<=0: return 0
        r=self.s.get(self.url, headers={'Range':f'bytes={self.pos}-{self.pos+n-1}'}, timeout=300)
        b[:n]=r.content; self.pos+=n; self.n+=1; self.bytes+=n; return n
