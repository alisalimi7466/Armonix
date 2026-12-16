package app.armonix;
import android.content.Context;
import android.graphics.Canvas;
import android.os.*;
import android.view.View;

final class SpaceView extends View {
    private static final java.util.Set<SpaceView> observers=java.util.Collections.newSetFromMap(new java.util.WeakHashMap<>());
    static void flightChanged(){synchronized(observers){for(SpaceView view:observers)view.postInvalidate();}}
    @Override protected void onAttachedToWindow(){super.onAttachedToWindow();synchronized(observers){observers.add(this);}invalidate();}
    private final FlightRenderer renderer=new FlightRenderer();
    private final PowerManager power;
    private boolean foreground=true;
    SpaceView(Context c){super(c);power=(PowerManager)c.getSystemService(Context.POWER_SERVICE);setContentDescription("Spacecraft ignites on its launch pad and rises through layers of atmosphere");}
    void visible(boolean value){foreground=value;removeCallbacks(frame);if(value)invalidate();}
    private final Runnable frame=()->invalidate();
    @Override protected void onDraw(Canvas c){
        super.onDraw(c);boolean active=TunnelService.running||TunnelService.starting;
        boolean reduced=android.provider.Settings.Global.getFloat(getContext().getContentResolver(),android.provider.Settings.Global.ANIMATOR_DURATION_SCALE,1f)==0;
        double elapsed=active?Math.max(0,(SystemClock.elapsedRealtime()-TunnelService.startedAt)/1000.0):0;
        renderer.draw(c,getWidth(),getHeight(),reduced?0:elapsed,active);
        removeCallbacks(frame);
        if(active&&foreground&&isShown()&&!reduced){int interval=power.isPowerSaveMode()?83:42;if(Build.VERSION.SDK_INT>=29&&power.getCurrentThermalStatus()>=PowerManager.THERMAL_STATUS_SEVERE)interval=200;postDelayed(frame,interval);}
    }
    @Override protected void onDetachedFromWindow(){synchronized(observers){observers.remove(this);}removeCallbacks(frame);super.onDetachedFromWindow();}
}
