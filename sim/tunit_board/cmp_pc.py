# compare our retire-PC log with MAME's PC trace; tolerate interrupt entries
import sys
ours=[l.strip() for l in open(sys.argv[1])]
ref=[l.strip() for l in open(sys.argv[2])]
# find alignment: our dbg_pc at retire may be the next PC; try offsets
for off in (0,1,-1):
    m=sum(1 for i in range(1,2000) if 0<=i+off<len(ours) and ours[i+off]==ref[i])
    print('offset',off,'matches in first 2000:',m)
off=max((0,1,-1),key=lambda o:sum(1 for i in range(1,2000) if 0<=i+o<len(ours) and ours[i+o]==ref[i]))
if off<0: ref=ref[-off:]; off=0
i=0;j=off;skips=0;rdup=0;first_div=None
while i<len(ref) and j<len(ours):
    if ref[i]==ours[j]: i+=1;j+=1;continue
    # resync: look ahead in ours a little (interrupt entries) 
    k=next((k for k in range(1,4) if j+k<len(ours) and ours[j+k]==ref[i]),None)
    if k is not None: skips+=1;j+=k;continue
    if i>0 and ref[i]==ref[i-1]: rdup+=1;i+=1;continue
    first_div=(i,j);break
print('compared ref instrs:',i,'our extra entries skipped:',skips,'ref repeated entries skipped:',rdup)
if first_div:
    i,j=first_div
    print('DIVERGE at ref #%d'%i); print(' ref :',ref[max(0,i-5):i+5]); print(' ours:',ours[max(0,j-5):j+5])
else: print('no divergence')
