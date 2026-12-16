package app.armonix;
import android.content.Context;
import android.graphics.*;
import android.os.*;
import android.view.View;

final class SpaceView extends View {
    private final Paint p=new Paint(3);
    private final long birth=SystemClock.elapsedRealtime();
    private boolean foreground=true;
    private final Path flame=new Path(),fins=new Path(),hull=new Path();
    private final Typeface font=Typeface.create("sans-serif-rounded",Typeface.BOLD);
    private final PowerManager power;
    SpaceView(Context c){super(c);power=(PowerManager)c.getSystemService(Context.POWER_SERVICE);setContentDescription("Armonix spacecraft ascending through space");}
    void visible(boolean value){foreground=value;if(value)invalidate();}
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);float w=getWidth(),h=getHeight(),d=getResources().getDisplayMetrics().density;
        float t=(SystemClock.elapsedRealtime()-birth)/1000f;boolean flying=TunnelService.running||TunnelService.starting;
        boolean reduced=android.provider.Settings.Global.getFloat(getContext().getContentResolver(),android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,1f)==0;
        float phase=reduced?0:t; p.setColor(Color.rgb(85,216,195));
        for(int i=0;i<48;i++){float x=(i*97%997)/997f*w,y=((i*61%211)/211f*h+(flying?phase*25*d:phase*2*d))%h;p.setAlpha(i%3==0?150:60);c.drawRoundRect(x,y,x+1.6f*d,y+(flying?6:2)*d,d,d,p);}
        p.setAlpha(255);float ascent=flying?Math.min(1,(SystemClock.elapsedRealtime()-TunnelService.startedAt)/8000f):0;
        float ground=h-24*d+ascent*h;p.setColor(Color.rgb(24,62,75));c.drawOval(-w*.2f,ground,w*1.2f,ground+w*.5f,p);
        c.save();c.translate(w/2,h*.45f+(flying?-15:45)*d+(float)Math.sin(phase*1.7)*3*d);c.scale(d,d);
        if(flying){p.setColor(Color.rgb(255,66,34));flame.reset();flame.moveTo(-12,39);flame.quadTo(-15,65,0,92+(float)Math.sin(phase*14)*10);flame.quadTo(15,65,12,39);flame.close();c.drawPath(flame,p);p.setColor(Color.rgb(255,183,65));c.drawOval(-6,38,6,70+(float)Math.sin(phase*11)*4,p);}
        p.setColor(Color.rgb(70,206,190));fins.reset();fins.moveTo(-16,0);fins.lineTo(-34,42);fins.lineTo(34,42);fins.lineTo(16,0);c.drawPath(fins,p);
        p.setColor(Color.rgb(225,235,242));hull.reset();hull.moveTo(0,-65);hull.cubicTo(32,-35,24,16,19,40);hull.lineTo(-19,40);hull.cubicTo(-24,16,-32,-35,0,-65);c.drawPath(hull,p);
        p.setColor(Color.rgb(13,42,61));c.drawCircle(0,-23,12,p);p.setColor(Color.CYAN);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2);c.drawCircle(0,-23,13,p);p.setStyle(Paint.Style.FILL);p.setColor(Color.WHITE);c.drawOval(-7,-31,-3,-23,p);
        p.setColor(Color.rgb(22,72,78));p.setTextSize(15);p.setTypeface(font);c.drawText("A",-5,20,p);
        c.save();c.translate(83,-5+(float)Math.sin(phase)*5);c.rotate((float)Math.sin(phase)*7);p.setColor(Color.LTGRAY);c.drawRoundRect(-10,6,10,30,5,5,p);c.drawCircle(0,0,14,p);p.setColor(Color.rgb(20,76,100));c.drawRoundRect(-10,-5,10,5,5,5,p);p.setColor(Color.LTGRAY);c.drawLine(-6,27,-10,42,p);c.drawLine(6,27,10,42,p);c.restore();c.restore();
        if(foreground&&isShown()&&!reduced){int interval=power.isPowerSaveMode()||!flying?100:50;if(Build.VERSION.SDK_INT>=29&&power.getCurrentThermalStatus()>=PowerManager.THERMAL_STATUS_SEVERE)interval=200;postInvalidateDelayed(interval);}
    }
}
