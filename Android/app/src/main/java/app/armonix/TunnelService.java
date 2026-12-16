package app.armonix;

import android.app.*;
import android.content.*;
import android.net.VpnService;
import android.os.*;
import libv2ray.*;
import java.util.concurrent.*;

public final class TunnelService extends VpnService {
    static volatile boolean running=false, ready=false, starting=false;
    static volatile String status="Ready for launch";
    static volatile long download=0,upload=0,startedAt=0;
    static volatile CoreController core;
    private ParcelFileDescriptor tun;
    private final ExecutorService worker=Executors.newSingleThreadExecutor();
    private final Handler main=new Handler(Looper.getMainLooper());
    @Override public int onStartCommand(Intent intent,int flags,int id){
        if(intent==null||"STOP".equals(intent.getAction())){worker.execute(()->{cleanup();status="Ready for launch";stopSelf();});return START_NOT_STICKY;}
        if(starting||running)return START_NOT_STICKY;
        startedAt=SystemClock.elapsedRealtime();starting=true;status="Preparing tunnel…";SpaceView.flightChanged();
        NotificationManager nm=getSystemService(NotificationManager.class);nm.createNotificationChannel(new NotificationChannel("vpn","Armonix VPN",NotificationManager.IMPORTANCE_LOW));
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,1,new Intent(this,TunnelService.class).setAction("STOP"),PendingIntent.FLAG_IMMUTABLE);
        Notification n=new Notification.Builder(this,"vpn").setSmallIcon(app.armonix.R.drawable.rocket).setContentTitle("Armonix").setContentText("Personal VPN service • tap to open").setContentIntent(open).setOngoing(true).addAction(new Notification.Action.Builder(null,"Disconnect",stop).build()).build();
        startForeground(1,n);
        worker.execute(()->{
            try {
                String source=intent.getStringExtra("source");if(source==null)throw new Exception();
                String dns=getSharedPreferences("settings",0).getString("dns","1.1.1.1");
                String config=ProfileParser.config(source,true,dns);
                Libv2ray.initCoreEnv(getFilesDir().getAbsolutePath(),"");
                core=Libv2ray.newCoreController(new CoreCallbackHandler(){public long startup(){return 0;}public long shutdown(){return 0;}public long onEmitStatus(long code,String text){return 0;}});
                tun=new Builder().setSession("Armonix").setMtu(1280).addAddress("10.77.0.2",30).addAddress("fd77::2",126).addRoute("0.0.0.0",0).addRoute("::",0).addDnsServer(dns).addDisallowedApplication(getPackageName()).setBlocking(false).establish();
                if(tun==null)throw new Exception("VPN permission required");
                // The core owns its duplicate; the service retains and closes the original descriptor.
                int fd=ParcelFileDescriptor.dup(tun.getFileDescriptor()).detachFd();
                try{core.startLoop(config,fd);}catch(Exception e){ParcelFileDescriptor.adoptFd(fd).close();throw e;}
                running=true;starting=false;ready=false;download=upload=0;status="Tunnel active · checking internet…";
                try{core.measureDelay("https://www.gstatic.com/generate_204");ready=true;status="Connected · HTTPS verified";}catch(Exception e){status="Tunnel active · internet check failed";}
            }catch(Exception e){cleanup();status="Connection failed. Check config and server.";stopSelf();}
        });
        return START_NOT_STICKY;
    }
    private synchronized void cleanup(){
        try{if(core!=null)core.stopLoop();}catch(Exception ignored){}core=null;
        try{if(tun!=null)tun.close();}catch(Exception ignored){}tun=null;
        running=ready=starting=false;SpaceView.flightChanged();stopForeground(STOP_FOREGROUND_REMOVE);
    }
    @Override public void onRevoke(){worker.execute(()->{cleanup();status="VPN permission revoked";stopSelf();});super.onRevoke();}
    @Override public void onDestroy(){worker.execute(this::cleanup);worker.shutdown();super.onDestroy();}
}
