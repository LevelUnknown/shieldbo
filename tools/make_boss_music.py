## Original NES-style boss loop for Shieldbo: E minor, 150 BPM, 16 bars, pulse lead + pulse arp + triangle bass + noise drums.
import numpy as np, wave, sys
SR=22050; BPM=150; S16=60/BPM/4; BAR=16
NOTES={'C':0,'C#':1,'D':2,'D#':3,'E':4,'F':5,'F#':6,'G':7,'G#':8,'A':9,'A#':10,'B':11}
def hz(n):
    name,octv=n[:-1],int(n[-1]); return 440*2**((NOTES[name]+12*(octv+1)-69)/12)
N=16*BAR; total=int(N*S16*SR)+SR
out=np.zeros(total)
rng=np.random.default_rng(7)
def place(sig,t0):
    i=int(t0*SR); out[i:i+len(sig)]+=sig[:max(0,total-i)]
def env(n,a=0.004,r=0.03,sus=1.0,dec=None):
    e=np.ones(n)*sus; ai=min(n,int(a*SR)); e[:ai]=np.linspace(0,1,ai) if ai else e[:ai]
    if dec: e*=np.exp(-np.arange(n)/SR/dec)
    ri=min(n,int(r*SR)); e[n-ri:]*=np.linspace(1,0,ri) if ri else 1
    return e
def pulse(f,dur,duty,vol,dec=None,vib=0):
    n=int(dur*SR); t=np.arange(n)/SR
    ph=np.cumsum(f*(1+vib*np.sin(2*np.pi*5.5*t)*np.clip(t/0.15-0.5,0,1))/SR)
    return np.where((ph%1)<duty,1.0,-1.0)*vol*env(n,dec=dec)
def tri(f,dur,vol):
    n=int(dur*SR); ph=(np.arange(n)*f/SR)%1
    return (4*np.abs(ph-0.5)-1)*vol*env(n,r=0.01)
def noise(dur,vol,dec,hp=False):
    n=int(dur*SR); x=rng.choice([-1.0,1.0],n)
    if hp: x=np.diff(np.concatenate([[0],x]))*0.5
    return x*vol*np.exp(-np.arange(n)/SR/dec)
def kick(vol):
    n=int(0.12*SR); t=np.arange(n)/SR; f=50+110*np.exp(-t/0.025)
    return np.sin(2*np.pi*np.cumsum(f)/SR)*vol*np.exp(-t/0.06)
# ---- lead (note, 16ths)
A=[('E5',2),('E5',2),('G5',2),('E5',2),('B5',4),('A5',2),('G5',2), ('F#5',2),('G5',2),('A5',4),('G5',4),('F#5',4),
   ('E5',2),('E5',2),('G5',2),('E5',2),('C6',4),('B5',2),('A5',2), ('G5',2),('A5',2),('B5',4),('A5',4),('G5',4),
   ('F#5',2),('F#5',2),('A5',2),('F#5',2),('D6',4),('C6',2),('B5',2), ('A5',2),('B5',2),('C6',4),('B5',4),('A5',4),
   ('D#5',4),('F#5',4),('B5',4),('A5',2),('G5',2), ('F#5',8),('D#5',4),('B4',4)]
B=[('B5',2),('B5',2),('r',2),('B5',2),('E6',4),('D6',2),('B5',2), ('G5',2),('A5',2),('B5',2),('D6',2),('E6',8),
   ('C6',2),('C6',2),('r',2),('C6',2),('G6',4),('E6',2),('C6',2), ('B5',2),('C6',2),('D6',2),('E6',2),('G6',8),
   ('A5',2),('A5',2),('r',2),('A5',2),('F#6',4),('E6',2),('D6',2), ('C6',2),('D6',2),('E6',2),('F#6',2),('A6',8),
   ('F#6',4),('D#6',4),('B5',4),('F#5',4), ('B5',2),('A5',2),('G5',2),('F#5',2),('D#5',4),('B4',4)]
pos=0
for n,l in A+B:
    if n!='r':
        d=l*S16*0.92; place(pulse(hz(n),d,0.25,0.16,vib=0.006 if l>=4 else 0),pos*S16)
    pos+=l
assert pos==N, pos
# ---- chords per 2 bars: Em C D B (x2)
CH=[('E',['E4','G4','B4']),('C',['C4','E4','G4']),('D',['D4','F#4','A4']),('B',['B3','D#4','F#4'])]*2
ROOT={'E':'E2','C':'C2','D':'D2','B':'B1'}
for k,(r,tones) in enumerate(CH):
    for s in range(32):
        bar16=k*32+s; t0=bar16*S16
        # arp: 16ths up-down, quieter in A
        seq=[tones[0],tones[1],tones[2],tones[1]]
        place(pulse(hz(seq[s%4])*(2 if k>=4 else 1),S16*0.8,0.125,0.05 if k<4 else 0.06,dec=0.08),t0)
        # bass: A = driving 8ths low/high; B = gallop
        rt=ROOT[r]; hi=rt[:-1]+str(int(rt[-1])+1)
        if k<4:
            if s%2==0: place(tri(hz(rt if (s//2)%2==0 else hi),S16*1.8,0.32),t0)
        else:
            if s%4 in (0,2,3): place(tri(hz(hi if s%8==6 else rt),S16*0.9,0.34),t0)
        # drums
        if s%8==0 or (k>=4 and s%16==14): place(kick(0.55),t0)
        if s%8==4: place(noise(0.13,0.22,0.045)+0.12*np.sin(2*np.pi*190*np.arange(int(0.13*SR))/SR)*np.exp(-np.arange(int(0.13*SR))/SR/0.03),t0)
        if s%2==0: place(noise(0.035,0.07 if s%4 else 0.09,0.012,hp=True),t0)
        if k>=4 and s%2==1: place(noise(0.03,0.04,0.008,hp=True),t0)
loop=int(N*S16*SR)
tail=out[loop:]; out=out[:loop]; out[:len(tail)]+=tail  # wrap ring-out into the start so the loop is seamless
out/=np.max(np.abs(out))/0.46
w=wave.open(sys.argv[1],'wb');w.setnchannels(1);w.setsampwidth(2);w.setframerate(SR)
w.writeframes((out*32767).astype('<i2').tobytes());w.close()
print(len(out)/SR,'s')
