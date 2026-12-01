# Independent maths for the share copy's colour test.
# Input: Display P3 R'G'B' (sRGB curve), stored in the master as BT.601 full-range 10-bit Y'CbCr.
# Output: what a correct conversion stores: BT.709 primaries, sRGB curve, BT.709 matrix, limited range 8-bit.
def eotf(v): return v/12.92 if v <= 0.04045 else ((v+0.055)/1.055)**2.4
def oetf(v): return 12.92*v if v <= 0.0031308 else 1.055*v**(1/2.4)-0.055
P3_TO_XYZ = [[0.4865709486482162,0.26566769316909306,0.1982172852343625],
             [0.2289745640697488,0.6917385218365064,0.079286914093745],
             [0.0,0.04511338185890264,1.043944368900976]]
XYZ_TO_709 = [[3.2409699419045226,-1.537383177570094,-0.4986107602930034],
              [-0.9692436362808796,1.8759675015077202,0.04155505740717559],
              [0.05563007969699366,-0.20397695888897652,1.0569715142428786]]
def mul(m,v): return [sum(m[r][c]*v[c] for c in range(3)) for r in range(3)]
def ycc(rgb,kr,kb):
    r,g,b = rgb; kg = 1-kr-kb
    y = kr*r+kg*g+kb*b
    return y,(b-y)/(2*(1-kb)),(r-y)/(2*(1-kr))
def master10(rgb):                       # 601 full range, 10-bit
    y,cb,cr = ycc(rgb,0.299,0.114)
    return round(y*1023), round(512+cb*1023), round(512+cr*1023)
def limited8(rgb):                       # 709 limited, 8-bit
    y,cb,cr = ycc(rgb,0.2126,0.0722)
    return 16+219*y, 128+224*cb, 128+224*cr
for name,p3 in [("grey",(0.5,0.5,0.5)),("red",(0.80,0.25,0.20)),("blue",(0.25,0.35,0.85)),("green",(0.30,0.70,0.35)),("pink",(0.9,0.5,0.7))]:
    lin709 = mul(XYZ_TO_709, mul(P3_TO_XYZ,[eotf(v) for v in p3]))
    ok = all(0 <= v <= 1 for v in lin709)
    full = limited8([oetf(min(1,max(0,v))) for v in lin709])
    retag = limited8(p3)
    print(name, "p3", p3, "master10", master10(p3), "in709gamut", ok,
          "converted %.1f %.1f %.1f" % full, "retagged %.1f %.1f %.1f" % retag,
          "maxdiff %.1f" % max(abs(a-b) for a,b in zip(full,retag)))
