import os,sys
os.environ["NF"]="10"; os.environ["OUTDIR"]="<scratchpad>/master-bench/test"
sys.path.insert(0,"<scratchpad>/master-bench/tools")
from bench import *
run("t_x264rgb","mp4","format=bgr24",["-c:v","libx264rgb","-crf","0","-preset","ultrafast","-g","60"],rgb=True)
run("t_x265_gbrp","mp4","format=gbrp",["-c:v","libx265","-preset","ultrafast","-x265-params","lossless=1:keyint=60","-tag:v","hvc1"],rgb=True)
run("t_vt420","mp4",tocmd("yuv420p"),["-c:v","hevc_videotoolbox","-q:v","75","-g","60","-tag:v","hvc1","-allow_sw","0","-require_sw","0"]+CS)
