import sys
sys.path.insert(0,"<scratchpad>/master-bench/tools")
from bench import *
import glob
# PNG baseline
tot=sum(os.path.getsize(SRC%i) for i in range(N))
r={"name":"png_baseline","bytes":tot,"bytes_per_frame":tot/N,"gb_per_hour":tot/N*3600/1e9}
print(json.dumps(r),flush=True); open(B+"/results.jsonl","a").write(json.dumps(r)+"\n")
# decode-only baselines (PNG decode + conversion cost, no encode)
baseline("base_decode_yuv420p",tocmd("yuv420p"))
baseline("base_decode_yuv444p",tocmd("yuv444p"))
baseline("base_decode_p010",tocmd("p010le"))
baseline("base_decode_gbrp","format=gbrp")
baseline("base_decode_bgr24","format=bgr24")
VT=lambda q,extra=[]:["-c:v","hevc_videotoolbox","-q:v",str(q),"-g","60","-tag:v","hvc1","-allow_sw","0","-require_sw","0"]+extra+CS
for q in (60,75,90):
    run(f"vt_hevc_420_8bit_q{q}","mp4",tocmd("yuv420p"),VT(q))
run("vt_hevc_420_10bit_q75","mp4",tocmd("p010le"),VT(75,["-profile:v","main10"]))
run("vt_hevc_422_10bit_q75","mp4",tocmd("p210le"),VT(75,["-profile:v","main42210"]))
run("vt_hevc_444_attempt_q75","mp4",tocmd("yuv444p"),VT(75,["-profile:v","rext"]))
run("x265_yuv444p_lossless_ultrafast","mp4",tocmd("yuv444p"),["-c:v","libx265","-pix_fmt","yuv444p","-preset","ultrafast","-g","60","-x265-params","lossless=1","-tag:v","hvc1"]+CS)
run("x265_gbrp_lossless_ultrafast","mp4","format=gbrp",["-c:v","libx265","-pix_fmt","gbrp","-preset","ultrafast","-g","60","-x265-params","lossless=1","-tag:v","hvc1"],rgb=True)
run("x265_yuv444p_crf10_superfast","mp4",tocmd("yuv444p"),["-c:v","libx265","-pix_fmt","yuv444p","-preset","superfast","-crf","10","-g","60","-tag:v","hvc1"]+CS)
run("x264_yuv444p_crf10_veryfast","mp4",tocmd("yuv444p"),["-c:v","libx264","-pix_fmt","yuv444p","-preset","veryfast","-crf","10","-g","60"]+CS)
run("x264rgb_crf0_ultrafast","mp4","format=bgr24",["-c:v","libx264rgb","-crf","0","-preset","ultrafast","-g","60"],rgb=True)
run("prores_vt_4444","mov",tocmd("yuv444p10le"),["-c:v","prores_videotoolbox","-profile:v","4444"]+CS)
print("DONE",flush=True)
