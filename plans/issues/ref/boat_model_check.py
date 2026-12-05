"""Throwaway Python check of the ticket 04 boat model (written while planning).
Steady state with ideal trim (AoA 15/14 deg) and a PD helm holding heading 0.
Run: python3 boat_model_check.py  -> prints kn, heel, rudder, leeway per case.
Not part of the game. The GDScript in ticket 04 is the source of truth; use this only
to see roughly what the starting constants give before tuning in Godot.
"""
import math
FIX=None
KCL=3.6
XM=-2.0
D=math.radians
rho_a=1.225;rho=1025;g=9.81;m=5126;mu=m*1.06;mw=m*1.65;Iz=42000;Ix=21000
LWL=8.53;Sw=25;Ak=2.0;Ar=0.55;xr=-4.2;xk=0.35
FN=[(0,0),(0.15,0.0002),(0.2,0.0008),(0.25,0.002),(0.3,0.0045),(0.35,0.01),(0.4,0.022),(0.45,0.075),(0.5,0.2)]
GZ=[(a,b*0.72) for a,b in [(0,0),(10,.23),(20,.44),(30,.60),(45,.72),(60,.70),(75,.55),(90,.38),(105,.17),(120,0),(180,-.5)]]
def interp(t,x):
    if x<=t[0][0]: return t[0][1]
    for (a,b),(c,d) in zip(t,t[1:]):
        if x<=c: return b+(d-b)*(x-a)/(c-a)
    (a,b),(c,d)=t[-2],t[-1]; return d+(d-b)/(c-a)*(x-c)
def clcd(al,clmax):
    a=math.degrees(al)
    if a<=0: cl=-0.5*clcd(-al,clmax)[0] if a<0 else 0; return cl,0.08
    if a<4: return clmax*0.25*a/4,0.08
    if a<=20: return clmax*(0.25+0.75*(a-4)/16),0.03
    fp=1.05*math.sin(2*al)
    if a<30: cl=clmax+(fp-clmax)*(a-20)/10
    else: cl=fp
    return cl,0.03+1.25*math.sin(al)**2*min(1,(a-20)/10)
def run(tws_kn,twa,T=240,lift=1.0,resid=1.0,reef=0,furl=1.0,out=False):
    tw=tws_kn*0.514444
    u=0.5;v=0;r=0;psi=0;phi=0;p=0;rud=0
    # wind from angle twa relative to heading 0 => from=twa, positive twa from starboard
    wf=D(twa); vwind=(-math.sin(wf)*tw, math.cos(wf)*tw)  # air goes toward
    dt=1/240;hist=[]
    for i in range(int(T/dt)):
        f=(math.sin(psi),-math.cos(psi)); s=(math.cos(psi),math.sin(psi))
        vg=(u*f[0]+v*s[0],u*f[1]+v*s[1])
        vw6=(vwind[0]*0.6**(1/7),vwind[1]*0.6**(1/7))
        app=(vw6[0]-vg[0],vw6[1]-vg[1]); au=app[0]*f[0]+app[1]*f[1]; aw=app[0]*s[0]+app[1]*s[1]
        beta=math.atan2(-aw,-au); B=abs(beta); Va=math.hypot(au,aw); q=0.5*rho_a*Va*Va
        Fu=Fw=N=0; Mh=0
        ARe=6.5 if B<D(60) else (3.25 if B>D(90) else 6.5-3.25*(B-D(60))/D(30))
        fh=math.cos(phi)**2*(0.3 if abs(phi)>D(45) else 1)
        for name,area,clmax,base,span,zce,xce in [("m",23.4*[1,.78,.58][reef],1.35,5,85,5.4-0.5*reef,XM),("j",25*furl,1.45,8,57,4.6,1.6)]:
            lim=D(base+0)  # sheet chosen to aoa
            tgt=15 if name=="m" else 14
            sheet=min(1,max(0,(math.degrees(B)-tgt-base)/span)) if FIX is None else FIX
            lim=D(base+sheet*span); delta=min(lim,B); al=B-delta
            cl,cd=clcd(al,clmax); cl*=lift; cd+=cl*cl*(1/(math.pi*ARe)+0.005)
            if name=="j" and B>D(150): bl=1-0.8*(B-D(150))/D(30); cl*=bl; cd*=bl
            L=q*area*cl*fh; Dd=q*area*cd*fh
            fu=L*math.sin(B)-Dd*math.cos(B); fs=L*math.cos(B)+Dd*math.sin(B); fw=-math.copysign(1,beta)*fs
            Fu+=fu;Fw+=fw; N+=(xce-0.012*abs(math.degrees(phi)))*fw - fu*zce*math.sin(phi); Mh+=fw*(zce+0.8)*math.cos(phi)
        V=math.hypot(u,v); fade=min(1,max(0,(V-0.2)/0.4)); fade=fade*fade*(3-2*fade)
        # keel
        ak=math.atan2(v+xk*r,abs(u)+1e-6); akc=max(-D(16),min(D(16),ak)); clk=KCL*akc*(1-0.4*abs(phi))*fade
        Lk=0.5*rho*V*V*Ak*clk; Fw+=-Lk; N+=xk*(-Lk); Fu+=-0.5*rho*V*V*Ak*clk*clk/(math.pi*2.2)
        # rudder (helm PD toward heading 0)
        tgt=max(-D(35),min(D(35),-(1.3*psi+1.6*r)*-1)); tgt=max(-D(35),min(D(35),-1.3*psi-1.6*r))
        rud+=max(-dt,min(dt,tgt-rud))
        ur=0.9*u; ar=rud+math.atan2(0.6*v+xr*r,abs(ur)+1e-6); arc=max(-D(22),min(D(22),ar))
        clr=4.0*arc*math.cos(phi)**2*(0.3 if abs(phi)>D(35) else 1)
        Lr=0.5*rho*ur*ur*Ar*clr; Fw+=-Lr*-1 if False else -Lr
        N+=xr*(-Lr)
        # hull
        Re=max(1e5,abs(u)*0.7*LWL/1.19e-6); Cf=0.075/(math.log10(Re)-2)**2
        Rf=0.5*rho*u*u*Sw*Cf; Fn=abs(u)/math.sqrt(g*LWL); Rr=resid*m*g*interp(FN,Fn)*(1+0.68*math.sin(phi)**2)
        Fu-=math.copysign(Rf+Rr,u)
        Fw-=0.5*rho*1.0*6*v*abs(v)
        N-=20000*r+59000*r*abs(r)
        Mr=m*g*math.copysign(interp(GZ,abs(math.degrees(phi))),phi)
        ud=(Fu+mw*v*r)/mu; vd=(Fw-mu*u*r)/mw; rd=N/Iz; pd=(Mh-Mr-26000*p)/Ix
        u+=ud*dt;v+=vd*dt;r+=rd*dt;p+=pd*dt;phi+=p*dt;psi+=r*dt
        if i%240==0: hist.append((u/0.514444,math.degrees(phi),math.degrees(rud),math.degrees(math.atan2(v,u)),math.degrees(psi)))
    last=hist[-30:]
    a=[sum(h[k] for h in last)/len(last) for k in range(5)]
    return a
import sys

if __name__=="__main__":
    for tws,twa,reef in [(10,43,0),(12,52,0),(12,90,0),(12,135,0),(12,165,0),(16,42,0),(20,90,1),(24,90,2)]:
        r=run(tws,twa,reef=reef)
        print(tws,twa,reef,'kn %.2f heel %.1f rud %.1f lee %.1f'%tuple(r[:4]))
