"""Original Twin Boards score. Python 3, no samples or MIDI files."""
from array import array
from functools import lru_cache
from pathlib import Path
from math import sin, exp, pi, tanh
import wave
import random
D = Path(__file__).resolve().parents[1]/"assets"/"score"
D.mkdir(exist_ok=True)
R = 24000

@lru_cache(None)
def voice(key, length, instrument):
	hz = 440*2**((key-69)/12)
	samples = array("f")
	for i in range(int(R*length)):
		t = i/R
		x = t*hz*2*pi
		fade = min(t*240,1,(length-t)*32)
		if instrument == "harp":
			v = (sin(x)+.32*sin(x*2.002)+.13*sin(x*3.014))*exp(-4*t)
		elif instrument == "reed":
			v = (.89*sin(x+.05*sin(29*t))+.12*sin(x*2)+.05*sin(x*3))*min(1,t*11)*exp(-1.55*t)
		elif instrument == "bass":
			v = (sin(x)+.19*sin(2*x)+.17*sin(3*x))*exp(-2.9*t)
		elif instrument == "drum":
			v = sin(x+6*(1-exp(-40*t)))*exp(-19*t)
		else:
			v = (sin(x)+.25*sin(x*2.7)*exp(-9*t)+.12*sin(x*4.09))*exp(-6*t)
		samples.append(v*fade)
	return samples

def note(beat, key, level, length, instrument="harp", pan=0):
	start = int(beat*unit*R)
	for i,v in enumerate(voice(key,round(length,3),instrument)):
		n = (start+i)%len(left)
		left[n] += v*level*(1-pan)
		right[n] += v*level*(1+pan)

def init(seconds):
	global left,right
	left = array("f",[0])*round(seconds*R)
	right = array("f",[0])*len(left)

def render(name, wet=.14):
	out = array("h")
	for n in range(len(left)):
		out.extend((int(25000*tanh(left[n]+wet*right[n-4277]+wet*.45*left[n-8648])),
					int(25000*tanh(right[n]+wet*left[n-5317]+wet*.45*right[n-7948]))))
	with wave.open(str(D/(name+".wav")),"wb") as f:
		f.setparams((2,2,R,0,"NONE",""))
		f.writeframes(out.tobytes())
# 16 bars of D-major / B-minor, related motifs with different step patterns.
chords = [(38,57,62,66),(33,57,61,64),(35,54,59,62),(31,55,59,62),(40,55,59,64),(42,57,61,66)]
pieces = [
	("menu",84,"01233410",[69,74,76,78,76,74,71,69,66,69,71,74,73,71,69,66]),
	("battle",108,"03214031",[74,78,81,78,76,74,69,71,74,71,69,66,64,69,73,76]),
	("boss",124,"25312412",[71,74,78,81,78,76,73,71,74,76,78,74,73,69,71,66]),
	("shop",93,"30412531",[71,74,78,74,69,66,64,66,67,71,69,64,66,69,74,73]),
	("victory",100,"03102310",[74,78,81,86,83,81,78,76,74,76,78,81,78,76,74,74])]
for name,tempo,changes,melody in pieces:
	unit = 60/tempo
	init(64*unit)
	for bar,ch in enumerate(changes*2):
		c = chords[int(ch)]
		base = bar*4
		note(base,c[0],.25,1.5,"bass")
		note(base+2,c[0]+7,.135,.85,"bass")
		for i,k in enumerate([1,2,3,2,1,3,2,3]):
			if (i+bar)%7 or name=="boss":
				note(base+i*.5+(.09 if i%2 and name=="shop" else 0),c[k],.108 if i%2 else .139,.9,pan=.29*(-1)**i)
		if name in ("battle","boss","victory"):
			for i in ([0,1.5,2,3.5] if name=="boss" else [0,2]):
				note(base+i,36,.18,.25,"drum")
		for i in range(2):
			j=(bar*2+i)%16
			if j in (7,15) and bar<8:
				continue
			t=base+i*2+(.5 if bar%3==2 and i==0 else 0)
			note(t,melody[j],.21,1.35,"reed" if bar%4<3 else "bell",-.12)
			if bar>=8 or j%4==1:
				note(t+.75,c[3]+12,.11,.75,"bell",.32)
			if bar>=8 and i:
				note(t+1.5,c[2]+12,.105,.6,"harp",-.25)
	render(name)
unit=.063
for name,seq in {"land":[51,45],"strike":[69,76],"coin":[86,90],"relic":[74,81,86],"sharp":[83,90],"growth":[62,66,69],"bomb":[45,38],"twin":[74,81,74],"mirror":[81,76,81],"gold":[78,86],"echo":[74,74,74],"infection":[66,69,71],"relay":[62,69,74,78],"swap":[64,69]}.items():
	init(.55)
	for i,key in enumerate(seq):
		instrument = "drum" if name in ("bomb","land") else "harp" if name in ("strike","growth","swap","relay") else "bell"
		note(i*.85,key,.42*(.64 if name=="echo" else .92)**i,.3,instrument,.22*(-1)**i)
	render(name,0)
