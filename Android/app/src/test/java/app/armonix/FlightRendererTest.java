package app.armonix;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import android.graphics.*;
import java.io.*;
import static org.junit.Assert.*;

@RunWith(RobolectricTestRunner.class)
@Config(sdk=28)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class FlightRendererTest {
    @Test public void ignitionPrecedesLiftOffAndWorldKeepsMoving(){
        var idle=new FlightRenderer.Frame(100,false);assertEquals(0,idle.ignition,0);assertEquals(0,idle.camera,0);
        var zero=new FlightRenderer.Frame(0,true);assertEquals(0,zero.ignition,0);assertEquals(0,zero.lift,0);
        FlightRenderer.Frame spark=new FlightRenderer.Frame(1,true),burn=new FlightRenderer.Frame(2.2,true);assertTrue(spark.ignition>0);assertTrue(spark.ignition<burn.ignition);assertEquals(0,burn.lift,0);
        var lift=new FlightRenderer.Frame(5,true);assertTrue(lift.lift>0);assertTrue(lift.camera>0);
        assertTrue(new FlightRenderer.Frame(30,true).camera>new FlightRenderer.Frame(20,true).camera);
    }
    @Test public void renderedFramesChangeAcrossLaunchAndCruise() throws Exception {
        FlightRenderer renderer=new FlightRenderer();File directory=new File("build/reports/flight-frames");directory.mkdirs();long previous=0;
        for(int t:new int[]{0,1,3,6,12,20,24}){
            Bitmap bitmap=Bitmap.createBitmap(720,360,Bitmap.Config.ARGB_8888);renderer.draw(new Canvas(bitmap),720,360,t,t!=0);
            long hash=1125899906842597L;for(int y=0;y<360;y+=3)for(int x=0;x<720;x+=3)hash=hash*31+bitmap.getPixel(x,y);
            assertNotEquals("Frame frozen at "+t,previous,hash);previous=hash;
            try(FileOutputStream file=new FileOutputStream(new File(directory,"flight-"+t+".png"))){assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,file));}bitmap.recycle();
        }
    }
}
