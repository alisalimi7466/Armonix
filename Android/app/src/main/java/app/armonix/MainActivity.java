package app.armonix;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.*;
import android.net.VpnService;
import android.os.*;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;
import libv2ray.Libv2ray;

public final class MainActivity extends Activity {
    private JSONArray profiles=new JSONArray();private boolean readable=true;
    private LinearLayout root,body,nav;private TextView status,metrics;private Button launch;private SpaceView scene;
    private int tab=0;private String filter="All";private final Map<String,Long> latency=new HashMap<>();
    private final ExecutorService worker=Executors.newFixedThreadPool(2);private final Handler handler=new Handler(Looper.getMainLooper());
    private boolean foreground=false,statsBusy=false,importing=false;private long lastStats=0;private int drawnState=-1;
    private boolean light(){return getSharedPreferences("settings",0).getBoolean("light",false);}
    private boolean fa(){return getSharedPreferences("settings",0).getBoolean("fa",true);}
    private String tr(String f,String e){return fa()?f:e;}
    private int ink(){return Color.parseColor(light()?"#142A38":"#E6EDF5");}
    private int muted(){return Color.parseColor(light()?"#536C7A":"#91A7B6");}
    private int dp(float x){return (int)(x*getResources().getDisplayMetrics().density);}
    private GradientDrawable bg(String color,int radius){GradientDrawable b=new GradientDrawable();b.setColor(Color.parseColor(color));b.setCornerRadius(dp(radius));return b;}
    private TextView text(String value,int size){TextView t=new TextView(this);t.setText(value);t.setTextColor(ink());t.setTextSize(size);t.setPadding(0,dp(8),0,dp(8));return t;}
    private Button button(String value,Runnable action){Button b=new Button(this);b.setText(value);b.setAllCaps(false);b.setTextColor(ink());b.setTextSize(15);b.setMinHeight(dp(52));b.setBackground(bg(light()?"#D9ECEA":"#19343E",18));b.setOnClickListener(v->action.run());return b;}
    private void add(View v){body.addView(v,new LinearLayout.LayoutParams(-1,-2));}
    private String selected(){return getSharedPreferences("settings",0).getString("selected","");}
    private JSONObject selectedProfile()throws Exception{for(int i=0;i<profiles.length();i++)if(profiles.getJSONObject(i).getString("id").equals(selected()))return profiles.getJSONObject(i);throw new Exception("Select a server first");}
    @Override public void onCreate(Bundle state){super.onCreate(state);try{profiles=new Vault(this).load();}catch(Exception e){readable=false;Toast.makeText(this,"Could not unlock saved profiles. Storage will not be overwritten.",Toast.LENGTH_LONG).show();}draw();}
    private void draw(){
        if(scene!=null)scene.visible(false);status=null;metrics=null;launch=null;
        root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setPadding(dp(18),dp(10),dp(18),dp(12));root.setBackground(new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{Color.parseColor(light()?"#EFF7FA":"#09121E"),Color.parseColor(light()?"#D8E9EF":"#102937")}));
        root.setOnApplyWindowInsetsListener((v,insets)->{if(Build.VERSION.SDK_INT>=30){android.graphics.Insets a=insets.getInsets(WindowInsets.Type.systemBars());v.setPadding(dp(18)+a.left,dp(10)+a.top,dp(18)+a.right,dp(12)+a.bottom);}else{v.setPadding(dp(18)+insets.getSystemWindowInsetLeft(),dp(10)+insets.getSystemWindowInsetTop(),dp(18)+insets.getSystemWindowInsetRight(),dp(12)+insets.getSystemWindowInsetBottom());}return insets;});
        TextView heading=text("A R M O N I X   ✦",26);heading.setTypeface(Typeface.create("sans-serif-rounded",Typeface.BOLD));root.addView(heading);
        ScrollView scroll=new ScrollView(this);body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);scroll.addView(body);root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        final float[] down={0,0};scroll.setOnTouchListener((v,e)->{if(e.getAction()==MotionEvent.ACTION_DOWN){down[0]=e.getX();down[1]=e.getY();}if(e.getAction()==MotionEvent.ACTION_UP){float dx=e.getX()-down[0];if(Math.abs(dx)>dp(100)&&Math.abs(dx)>Math.abs(e.getY()-down[1])*1.8){tab=Math.max(0,Math.min(2,tab+(dx<0?1:-1)));draw();}}return false;});
        if(tab==0)home();else if(tab==1)configs();else settings();
        nav=new LinearLayout(this);String[] names={tr("خانه","Home"),tr("کانفیگ","Configs"),tr("تنظیمات","Settings")};
        for(int i=0;i<3;i++){final int target=i;Button b=button((tab==i?"✦ ":"")+names[i],()->{tab=target;draw();});LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,dp(56),1);lp.setMargins(dp(2),dp(8),dp(2),0);nav.addView(b,lp);}root.addView(nav);setContentView(root);root.requestApplyInsets();
    }
    private void home(){
        status=text(TunnelService.status,14);status.setTextColor(Color.rgb(83,216,192));add(status);
        scene=new SpaceView(this);body.addView(scene,new LinearLayout.LayoutParams(-1,dp(280)));scene.visible(foreground);
        launch=button("",this::toggle);add(launch);updateLaunch();
        String name=tr("یک سرور انتخاب کن","Choose a server");try{name=selectedProfile().getString("name");}catch(Exception ignored){}
        add(text("🌐  "+name,20));metrics=text("↓ — Mbps       ↑ — Mbps",22);add(metrics);
        add(text(tr("نسخهٔ آزمایشی اندروید • اتصال واقعی روی گوشی هنوز آزموده نشده","Android alpha • device VPN validation pending"),12));
    }
    private void updateLaunch(){if(launch!=null)launch.setText(TunnelService.running||TunnelService.starting?tr("پایان پرواز ■","End flight ■"):tr("شروع صعود ↑","Launch ↑"));}
    private void toggle(){
        if(TunnelService.running||TunnelService.starting){startService(new Intent(this,TunnelService.class).setAction("STOP"));return;}
        try{selectedProfile();Intent consent=VpnService.prepare(this);if(consent!=null)startActivityForResult(consent,7);else connect();}catch(Exception e){message(tr("ابتدا یک کانفیگ انتخاب کن","Select a profile first"));}
    }
    private void connect(){try{
        if(Build.VERSION.SDK_INT>=33&&checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED)requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS},9);
        startForegroundService(new Intent(this,TunnelService.class).putExtra("source",selectedProfile().getString("source")));
    }catch(Exception e){message("Could not start VPN");}}
    @Override protected void onActivityResult(int request,int result,Intent data){super.onActivityResult(request,result,data);if(request==7&&result==RESULT_OK)connect();}
    private void configs(){
        add(button(tr("＋ افزودن کانفیگ یا اشتراک","＋ Add profile or subscription"),this::importDialog));
        List<String> groups=new ArrayList<>();groups.add("All");for(int i=0;i<profiles.length();i++){String g=profiles.optJSONObject(i).optString("group","Manual");if(!groups.contains(g))groups.add(g);}
        Spinner spinner=new Spinner(this);spinner.setAdapter(new ArrayAdapter<>(this,android.R.layout.simple_spinner_dropdown_item,groups));spinner.setSelection(Math.max(0,groups.indexOf(filter)));add(spinner);
        spinner.setOnItemSelectedListener(new android.widget.AdapterView.OnItemSelectedListener(){public void onNothingSelected(android.widget.AdapterView<?> a){}public void onItemSelected(android.widget.AdapterView<?> a,View v,int pos,long id){if(!filter.equals(groups.get(pos))){filter=groups.get(pos);draw();}}});
        add(button(tr("سنجش HTTPS و مرتب‌سازی","HTTPS ping & sort"),this::ping));
        List<JSONObject> visible=new ArrayList<>();for(int i=0;i<profiles.length();i++){JSONObject p=profiles.optJSONObject(i);if(filter.equals("All")||filter.equals(p.optString("group")))visible.add(p);}
        visible.sort(Comparator.comparingLong(p->latency.getOrDefault(p.optString("id"),Long.MAX_VALUE)));
        for(JSONObject p:visible){String id=p.optString("id"),name=p.optString("name"),flag=flag(name);Long ms=latency.get(id);
            Button b=button(flag+"  "+name+(selected().equals(id)?"  ✓":"")+"\n"+p.optString("group")+"  ·  "+(ms==null?"—":ms==Long.MAX_VALUE?"failed":ms+" ms"),()->{getSharedPreferences("settings",0).edit().putString("selected",id).apply();draw();});
            b.setOnLongClickListener(v->{if(importing){message("Import in progress");return true;}new AlertDialog.Builder(this).setMessage(tr("حذف این کانفیگ؟","Delete this profile?")).setPositiveButton("Delete",(a,z)->{try{JSONArray next=new JSONArray();for(int i=0;i<profiles.length();i++)if(!profiles.getJSONObject(i).getString("id").equals(id))next.put(profiles.getJSONObject(i));new Vault(this).save(next);profiles=next;draw();}catch(Exception e){message("Save failed");}}).setNegativeButton("Cancel",null).show();return true;});add(b);
        }
        if(visible.isEmpty())add(text(tr("کانفیگ یا لینک اشتراک را اضافه کن","Add a profile or subscription to get started"),16));
    }
    private String flag(String name){int[] points=name.codePoints().toArray();for(int i=0;i+1<points.length;i++)if(points[i]>=0x1F1E6&&points[i]<=0x1F1FF&&points[i+1]>=0x1F1E6&&points[i+1]<=0x1F1FF)return new String(points,i,2);return "🌐";}
    private void importDialog(){
        if(!readable||importing){message("Storage unavailable or import in progress");return;}
        LinearLayout form=new LinearLayout(this);form.setOrientation(LinearLayout.VERTICAL);form.setPadding(dp(20),dp(8),dp(20),0);
        EditText name=new EditText(this);name.setHint(tr("نام اشتراک (اختیاری)","Subscription name (optional)"));form.addView(name);
        EditText input=new EditText(this);input.setHint("https://… / vless://… / trojan://… / JSON");input.setMinLines(4);input.setMaxLines(8);input.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE|android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);form.addView(input);
        new AlertDialog.Builder(this).setTitle(tr("مسیر تازه","New route")).setView(form).setPositiveButton(tr("افزودن","Import"),(a,b)->{
            String raw=input.getText().toString().trim();String label=name.getText().toString().trim();importing=true;message(tr("در حال واردکردن…","Importing…"));
            worker.execute(()->{try{boolean sub=raw.startsWith("https://");if(raw.startsWith("http://"))throw new Exception("Subscription requires HTTPS");List<String> sources=ProfileParser.subscription(sub?fetch(raw):raw);
                JSONArray next=new JSONArray(profiles.toString());String group=sub?(label.trim().isEmpty()?"Sub "+(System.currentTimeMillis()%100000):label):"Manual";
                Set<String> existing=new HashSet<>();for(int i=0;i<next.length();i++)existing.add(next.getJSONObject(i).getString("source"));
                String first=null;for(String s:sources)if(!existing.contains(s)){String id=UUID.randomUUID().toString();if(first==null)first=id;next.put(ProfileParser.obj("id",id,"name",sub||label.trim().isEmpty()?ProfileParser.name(s):label,"source",s,"group",group));}
                if(next.length()>1000)throw new Exception("Maximum 1000 profiles");new Vault(this).save(next);String selectedId=first;
                runOnUiThread(()->{profiles=next;if(selected().isEmpty()&&selectedId!=null)getSharedPreferences("settings",0).edit().putString("selected",selectedId).apply();importing=false;draw();message("Imported "+sources.size()+" supported profiles");});
            }catch(Exception e){runOnUiThread(()->{importing=false;message("Import failed. Check HTTPS link and supported formats.");});}});
        }).setNegativeButton(tr("انصراف","Cancel"),null).show();
    }
    private String fetch(String address)throws Exception{
        for(int redirect=0;redirect<5;redirect++){URL url=new URL(address);if(!url.getProtocol().equals("https")||url.getUserInfo()!=null)throw new Exception("HTTPS required");HttpURLConnection c=(HttpURLConnection)url.openConnection();c.setInstanceFollowRedirects(false);c.setConnectTimeout(12000);c.setReadTimeout(12000);c.setRequestProperty("User-Agent","Armonix/1.1");
            try{int status=c.getResponseCode();if(status>=300&&status<400){address=new URL(url,c.getHeaderField("Location")).toString();continue;}if(status!=200)throw new Exception("HTTP error");try(InputStream in=c.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()){byte[] b=new byte[8192];int n;while((n=in.read(b))!=-1){if(out.size()+n>2097152)throw new Exception("Subscription too large");out.write(b,0,n);}return new String(out.toByteArray(),StandardCharsets.UTF_8);}}finally{c.disconnect();}}
        throw new Exception("Too many redirects");
    }
    private volatile boolean probing=false;
    private volatile int probeGeneration=0;
    private void ping(){if(probing)return;probing=true;final int generation=++probeGeneration;message("Testing HTTPS…");final List<JSONObject> queue=new ArrayList<>();for(int i=0;i<profiles.length();i++){JSONObject p=profiles.optJSONObject(i);if(filter.equals("All")||filter.equals(p.optString("group")))queue.add(p);}worker.execute(()->{try{Libv2ray.initCoreEnv(getFilesDir().getAbsolutePath(),"");for(JSONObject p:queue){if(generation!=probeGeneration||Thread.currentThread().isInterrupted())break;long ms;try{ms=Libv2ray.measureOutboundDelay(ProfileParser.config(p.getString("source"),false,"1.1.1.1"),"https://www.gstatic.com/generate_204");}catch(Exception e){ms=-1;}long value=ms;runOnUiThread(()->{if(generation!=probeGeneration)return;latency.put(p.optString("id"),value<0?Long.MAX_VALUE:value);if(foreground&&tab==1)draw();});}}finally{probing=false;}});}
    private void settings(){
        add(text(tr("تنظیمات مدار","Orbit settings"),24));
        add(button(tr("زبان: فارسی / English","Language: English / فارسی"),()->{getSharedPreferences("settings",0).edit().putBoolean("fa",!fa()).apply();draw();}));
        add(button(tr("تغییر حالت روز / شب","Toggle day / night"),()->{getSharedPreferences("settings",0).edit().putBoolean("light",!light()).apply();draw();}));
        add(button("DNS · "+getSharedPreferences("settings",0).getString("dns","1.1.1.1"),()->new AlertDialog.Builder(this).setTitle("DNS (reconnect to apply)").setItems(new String[]{"1.1.1.1","8.8.8.8"},(a,i)->{getSharedPreferences("settings",0).edit().putString("dns",i==0?"1.1.1.1":"8.8.8.8").apply();draw();}).show()));
        String id=getSharedPreferences("settings",0).getString("device",null);if(id==null){id=UUID.randomUUID().toString();getSharedPreferences("settings",0).edit().putString("device",id).apply();}TextView device=text("Device ID\n"+id,14);device.setTextIsSelectable(true);add(device);
        add(text(tr("کانفیگ‌ها با Android Keystore رمزگذاری می‌شوند. خود اپ برای جلوگیری از حلقه از VPN مستثناست. این نسخه آلفاست؛ آزمون سرعت و همهٔ قابلیت‌های مک هنوز منتقل نشده‌اند.","Profiles are encrypted with Android Keystore. Armonix itself bypasses the VPN to prevent loops. Alpha: speed test and full Mac feature parity are pending."),14));
        add(text("Armonix 1.1 · Xray 26.12.11",13));
        add(button(tr("بررسی به‌روزرسانی", "Check for updates"),this::checkUpdate));
    }
    private boolean checkingUpdate=false;
    private void checkUpdate(){
        if(checkingUpdate)return;checkingUpdate=true;message(tr("در حال بررسی…","Checking…"));
        worker.execute(()->{try{
            JSONArray releases=new JSONArray(fetch("https://api.github.com/repos/alisalimi7466/Armonix/releases?per_page=20"));
            String found=null;
            for(int i=0;i<releases.length();i++){JSONObject release=releases.getJSONObject(i);String tag=release.optString("tag_name");if(release.optBoolean("draft")||!tag.matches("v[0-9]+(\\.[0-9]+)*")||!newer(tag.substring(1),"1.1"))continue;
                JSONArray assets=release.optJSONArray("assets");if(assets==null)continue;for(int j=0;j<assets.length();j++)if("Armonix-Android-arm64.apk".equals(assets.getJSONObject(j).optString("name"))){found=tag;break;}if(found!=null)break;
            }
            String tag=found;runOnUiThread(()->{checkingUpdate=false;if(tag==null)message(tr("نسخهٔ شما به‌روز است: 1.1","You’re up to date: 1.1"));else new AlertDialog.Builder(this).setTitle("Armonix "+tag.substring(1)).setMessage(tr("نسخهٔ جدید را روی همین اپ نصب کن؛ اطلاعات با همان شناسه حفظ می‌شوند.","Install the new APK over this app to preserve its data.")).setPositiveButton(tr("دریافت آپدیت","Get update"),(a,b)->startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse("https://github.com/alisalimi7466/Armonix/releases/tag/"+tag)))).setNegativeButton(tr("بعداً","Later"),null).show();});
        }catch(Exception e){runOnUiThread(()->{checkingUpdate=false;message(tr("بررسی آپدیت ممکن نشد؛ اتصال اینترنت را بررسی کن.","Could not check for updates. Check your internet connection."));});}});
    }
    static boolean newer(String a,String b){String[] x=a.split("\\."),y=b.split("\\.");for(int i=0;i<Math.max(x.length,y.length);i++){int first=i<x.length?Integer.parseInt(x[i]):0,second=i<y.length?Integer.parseInt(y[i]):0;if(first!=second)return first>second;}return false;}
    private void message(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
    private final Runnable tick=new Runnable(){public void run(){if(!foreground)return;int state=TunnelService.running?2:TunnelService.starting?1:0;if(state!=drawnState){drawnState=state;updateLaunch();if(scene!=null)scene.invalidate();}if(status!=null)status.setText(TunnelService.status);
        if(tab==0&&TunnelService.running&&!statsBusy){statsBusy=true;long now=SystemClock.elapsedRealtime();double seconds=lastStats==0?2:Math.max(.5,(now-lastStats)/1000.0);lastStats=now;worker.execute(()->{try{long down=0,up=0;var core=TunnelService.core;if(core!=null)for(String row:core.queryAllOutboundTrafficStats().split(";")){String[] p=row.split(",");if(p.length==3&&p[0].equals("proxy")){if(p[1].equals("downlink"))down+=Long.parseLong(p[2]);else if(p[1].equals("uplink"))up+=Long.parseLong(p[2]);}}long d=down,u=up;runOnUiThread(()->{if(metrics!=null)metrics.setText(String.format(Locale.US,"↓ %.2f Mbps     ↑ %.2f Mbps",d*8/seconds/1e6,u*8/seconds/1e6));});}catch(Exception ignored){}finally{statsBusy=false;}});}handler.postDelayed(this,2000);}};
    @Override protected void onResume(){super.onResume();foreground=true;lastStats=0;if(scene!=null)scene.visible(true);handler.removeCallbacks(tick);handler.post(tick);}
    @Override protected void onPause(){foreground=false;probeGeneration++;if(scene!=null)scene.visible(false);handler.removeCallbacks(tick);super.onPause();}
    @Override protected void onDestroy(){handler.removeCallbacks(tick);worker.shutdownNow();super.onDestroy();}
}
