package app.armonix;
import android.graphics.*;

/** Deterministic world/camera renderer shared by the live View and pixel tests. */
final class FlightRenderer {
    static double smooth(double value){double x=Math.max(0,Math.min(1,value));return x*x*(3-2*x);}
    static final class Frame {
        final float ignition,lift,camera,sky;
        Frame(double seconds,boolean active){double t=active?Math.max(0,seconds):0;ignition=active?(float)smooth((t-.45)/1.8):0;lift=active?(float)smooth((t-2.4)/6):0;camera=active?(float)(150*smooth((t-3)/5)+Math.max(0,t-8)*42):0;sky=active?(float)smooth((t-3)/12):0;}
    }
    private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path flame=new Path(),hull=new Path(),fins=new Path();
    private final Typeface font=Typeface.create("monospace",Typeface.NORMAL);
    private int color(float r,float g,float b,float a){return Color.argb(Math.round(255*a),Math.round(255*r),Math.round(255*g),Math.round(255*b));}
    private void rect(Canvas c,float x,float y,float w,float h,int color,float radius){p.setColor(color);c.drawRoundRect(x,y,x+w,y+h,radius,radius,p);}
    private void oval(Canvas c,float x,float y,float w,float h,int color){p.setColor(color);c.drawOval(x,y,x+w,y+h,p);}
    private void label(Canvas c,String s,float x,float y,int size,int color){p.setColor(color);p.setTextSize(size);p.setTypeface(font);c.drawText(s,x,y+size,p);}
    void draw(Canvas c,float width,float height,double seconds,boolean active){
        float t=(float)seconds;Frame f=new Frame(t,active);c.save();c.scale(width/720,height/360);
        p.setShader(null);p.setColor(color(.06f-.04f*f.sky,.22f-.19f*f.sky,.34f-.27f*f.sky,1));c.drawRect(0,0,720,360,p);
        // Atmosphere becomes darker as the camera rises. No fake connection metrics are used.
        for(int i=0;i<18;i++){float a=i/18f;rect(c,0,i*20,720,20,color(.18f-.15f*f.sky,.48f-.40f*f.sky,.60f-.48f*f.sky,a*.7f),0);}
        for(int i=0;i<62;i++){float x=(i*97+19)%713,y=((i*67+23)%359+f.camera*.44f+(active?Math.max(0,t-8)*8:0))%360;rect(c,x,y,i%5==0?2:1,active&&f.lift>0?2+f.lift*5:2,color(.72f,.91f,1,.10f+f.sky*.65f),1);}
        float ground=305+f.camera;float[] levels={160,380,650,950};String[] labels={"LOWER ATMOSPHERE","STRATOSPHERE","UPPER ATMOSPHERE","EDGE OF SPACE"};
        for(int i=0;i<levels.length;i++){float y=305-levels[i]+f.camera;if(y>-180&&y<380){rect(c,0,y-140,720,140,color(.25f,.68f,.9f,.05f),0);rect(c,22,y,676,1,color(.61f,.86f,.95f,.24f),0);label(c,labels[i],24,y+7,9,color(.78f,.92f,1,.68f));}}
        for(int layer=0;layer<5;layer++){float y=ground-95-layer*210;if(y>-35&&y<390)for(int i=0;i<8;i++){float x=i*108+(layer%2)*37-42;oval(c,x,y+(i%3)*9,125,22,color(.91f,.98f,1,.20f-layer*.024f));oval(c,x+18,y-8+(i%3)*9,64,28,color(.91f,.98f,1,.16f));}}
        oval(c,-130,ground,980,340,color(.06f,.25f,.28f,1));oval(c,-130,ground+12,980,340,color(.05f,.17f,.22f,1));rect(c,284,ground-3,152,8,color(.48f,.63f,.67f,1),3);
        for(int i=0;i<9;i++)rect(c,294+i*16,ground-2,7,5,color(.92f,.70f,.33f,1),0);
        rect(c,279,ground-89,7,89,color(.32f,.51f,.57f,1),2);rect(c,279,ground-89,48,5,color(.32f,.51f,.57f,1),2);
        float base=299-f.lift*126+(active?(float)Math.sin(t*2)*f.lift*2:0);
        if(f.ignition>0){float length=f.ignition*(55+(float)Math.sin(t*17)*8),widthFlame=f.ignition*(14+(float)Math.sin(t*13)*2);flame.reset();flame.moveTo(360-widthFlame,base);flame.cubicTo(347,base+length*.55f,357,base+length*.8f,360,base+length);flame.cubicTo(364,base+length*.8f,374,base+length*.5f,360+widthFlame,base);flame.close();p.setColor(color(1,.20f,.08f,f.ignition));c.drawPath(flame,p);oval(c,354,base,12,length*.65f,color(1,.72f,.20f,f.ignition));
            for(int i=0;i<12;i++){float age=(t*.7f+i/12f)%1,x=360+(float)Math.sin(i*2.1)*age*(30+40*(1-f.lift));oval(c,x,base+age*65,3+6*age,4+4*age,color(1,.54f,.24f,(1-age)*.38f*f.ignition));}}
        c.save();c.translate(360,base);fins.reset();fins.moveTo(-18,-49);fins.lineTo(-40,1);fins.lineTo(40,1);fins.lineTo(18,-49);fins.close();p.setColor(color(.24f,.80f,.73f,1));c.drawPath(fins,p);
        hull.reset();hull.moveTo(0,-108);hull.cubicTo(37,-73,29,-32,22,-2);hull.lineTo(-22,-2);hull.cubicTo(-29,-32,-37,-73,0,-108);hull.close();p.setColor(color(.87f,.93f,.97f,1));c.drawPath(hull,p);
        oval(c,-14,-79,28,28,color(.13f,.80f,.83f,1));oval(c,-11,-76,22,22,color(.03f,.15f,.24f,1));oval(c,-7,-72,4,9,color(.77f,.96f,1,1));for(int i=-1;i<=1;i++)rect(c,i*6-1,-40,2,15,color(.45f,.56f,.63f,1),1);
        label(c,"A",-4,-23,14,color(.03f,.39f,.40f,1));rect(c,-16,-7,32,8,color(.06f,.17f,.23f,1),2);c.restore();
        float ay=(ground-28)*(1-f.lift)+(base-40+(float)Math.sin(t*1.3)*5)*f.lift;
        oval(c,457,ay-29,29,29,color(.91f,.96f,.98f,1));rect(c,461,ay-20,21,11,color(.06f,.27f,.37f,1),5);rect(c,460,ay,23,24,color(.84f,.91f,.95f,1),6);rect(c,466,ay+5,11,8,color(.17f,.62f,.61f,1),2);
        rect(c,457,ay+20,8,17,color(.80f,.87f,.92f,1),3);rect(c,477,ay+20,8,17,color(.80f,.87f,.92f,1),3);rect(c,452,ay+2,7,22,color(.67f,.76f,.82f,1),3);rect(c,485,ay-1,7,22,color(.88f,.94f,.97f,1),3);
        label(c,!active?"LAUNCH PAD":t<2.4?"IGNITION":t<9?"LIFT-OFF":"ASCENDING",24,20,11,color(.78f,.96f,1,1));c.restore();
    }
}
