import subprocess,os,time,resource
B="<scratchpad>/master-bench"
SRC="<local path>"
idx=[round(i*299/19) for i in range(20)]
pngs=sum(os.path.getsize(SRC%i) for i in idx)
print("sample idx",idx,"png mean bytes",pngs/20)
for q in (90,60):
    d=f"{B}/out/heic_q{q}"; os.makedirs(d,exist_ok=True)
    tot=0; w=0; c0=resource.getrusage(resource.RUSAGE_CHILDREN)
    for i in idx:
        t=time.time()
        r=subprocess.run(["/usr/bin/sips","-s","format","heic","-s","formatOptions",str(q),SRC%i,"--out",f"{d}/{i:09d}.heic"],capture_output=True,text=True)
        w+=time.time()-t
        if r.returncode: print(r.stderr); break
        tot+=os.path.getsize(f"{d}/{i:09d}.heic")
    c1=resource.getrusage(resource.RUSAGE_CHILDREN)
    cpu=(c1.ru_utime+c1.ru_stime)-(c0.ru_utime+c0.ru_stime)
    print(f"q{q}: mean bytes/frame {tot/20:.0f}  GB/hr {tot/20*3600/1e9:.3f}  wall ms/frame {w*50:.0f}  cpu ms/frame {cpu*50:.0f}  maxrss(children) {c1.ru_maxrss/1e6:.0f} MB")
