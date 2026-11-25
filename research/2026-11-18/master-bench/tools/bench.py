import subprocess, sys, os, re, json, time
B="<scratchpad>/master-bench"
SRC="<local path>"
FF="/opt/homebrew/bin/ffmpeg"
N=int(os.environ.get("NF","300"))
OUT=os.environ.get("OUTDIR",B+"/out")
os.makedirs(OUT,exist_ok=True)
INP=["-framerate","60","-start_number","0","-i",SRC,"-frames:v",str(N)]
CS=["-colorspace","bt709","-color_primaries","bt709","-color_trc","bt709","-color_range","tv"]
def tocmd(fmt):
    return f"scale=flags=accurate_rnd+full_chroma_int:out_color_matrix=bt709:out_range=tv,format={fmt}"
def timed(cmd,log):
    full=["/usr/bin/time","-lp"]+cmd
    r=subprocess.run(full,capture_output=True,text=True)
    open(log,"w").write(r.stderr[-20000:])
    e=r.stderr
    g=lambda p:float(re.search(p,e).group(1)) if re.search(p,e) else None
    real=g(r"real\s+([\d.]+)");user=g(r"user\s+([\d.]+)");sys_=g(r"sys\s+([\d.]+)");rss=g(r"(\d+)\s+maximum resident")
    return r.returncode,real,user,sys_,rss,e
def fid(name,path,rgb):
    dec = "format=gbrp" if rgb else "scale=flags=accurate_rnd+full_chroma_int:in_color_matrix=bt709:in_range=tv,format=gbrp"
    ps=f"{OUT}/{name}.psnr.txt"; ss=f"{OUT}/{name}.ssim.txt"
    fg=f"[0:v]trim=end_frame={N},{dec},split[a1][a2];[1:v]trim=end_frame={N},format=gbrp,split[b1][b2];[a1][b1]psnr=stats_file={ps}[o1];[a2][b2]ssim=stats_file={ss}[o2]"
    cmd=[FF,"-hide_banner","-nostats","-i",path,"-framerate","60","-start_number","0","-i",SRC,"-frames:v",str(N),"-filter_complex",fg,"-map","[o1]","-f","null","-","-map","[o2]","-f","null","-"]
    r=subprocess.run(cmd,capture_output=True,text=True)
    if r.returncode!=0: return {"fid_error":r.stderr[-600:]}
    P=[];S=[]
    for l in open(ps):
        m=re.search(r"mse_avg:(\S+) .*psnr_avg:(\S+)",l)
        P.append((float(m.group(1)),float("inf") if m.group(2)=="inf" else float(m.group(2))))
    for l in open(ss):
        m=re.search(r"All:(\S+)",l); S.append(float(m.group(1)))
    fin=[p for _,p in P]
    import math
    meanmse=sum(m for m,_ in P)/len(P)
    allp = float("inf") if meanmse==0 else 10*math.log10(255**2/meanmse)
    return {"frames_psnr":len(P),"frames_ssim":len(S),"psnr_mean_of_frames":(sum(fin)/len(fin)),"psnr_min":min(fin),"psnr_from_mean_mse":allp,"ssim_mean":sum(S)/len(S),"ssim_min":min(S)}
def run(name,ext,vf,vargs,rgb=False,keepmax=500e6):
    path=f"{OUT}/{name}.{ext}"
    cmd=[FF,"-hide_banner","-nostats","-y"]+INP+["-vf",vf]+vargs+[path]
    rc,real,user,sys_,rss,e=timed(cmd," "and f"{OUT}/{name}.enc.log")
    res={"name":name,"cmd":" ".join(cmd),"rc":rc}
    if rc!=0 or not os.path.exists(path):
        res["error"]=e[-800:]; print(json.dumps(res),flush=True); open(B+"/results.jsonl","a").write(json.dumps(res)+"\n"); return
    size=os.path.getsize(path)
    res.update(bytes=size,bytes_per_frame=size/N,gb_per_hour=size/N*3600/1e9,wall_s=real,cpu_s=(user or 0)+(sys_ or 0),cpu_ms_per_frame=((user or 0)+(sys_ or 0))*1000/N,rss_mb=(rss or 0)/1e6)
    res.update(fid(name,path,rgb))
    if size>keepmax: os.remove(path); res["deleted"]=True
    print(json.dumps(res),flush=True); open(B+"/results.jsonl","a").write(json.dumps(res)+"\n")
def baseline(name,vf):
    cmd=[FF,"-hide_banner","-nostats","-y"]+INP+["-vf",vf,"-f","null","-"]
    rc,real,user,sys_,rss,e=timed(cmd,f"{OUT}/{name}.log")
    res={"name":name,"cmd":" ".join(cmd),"rc":rc,"wall_s":real,"cpu_s":user+sys_,"cpu_ms_per_frame":(user+sys_)*1000/N,"rss_mb":rss/1e6}
    print(json.dumps(res),flush=True); open(B+"/results.jsonl","a").write(json.dumps(res)+"\n")
