#!/data/data/com.termux/files/usr/bin/bash
set -e
JDK=$(pkg search openjdk 2>/dev/null | grep -oE '^openjdk-[0-9]+' | sort -V | tail -1)
pkg install -y ${JDK:-openjdk-21} aapt aapt2 d8 apksigner zip
J="$HOME/android33.jar"
[ -f "$J" ] || { curl -L --fail -o "$J.tmp" https://raw.githubusercontent.com/Sable/android-platforms/master/android-33/android.jar && mv "$J.tmp" "$J"; }
W="$HOME/calc-app"; rm -rf "$W"; mkdir -p "$W"/{src,obj,assets,res/drawable}; cd "$W"

cat > AndroidManifest.xml <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.my.calc" android:versionCode="3" android:versionName="3.0">
 <uses-permission android:name="android.permission.VIBRATE"/>
 <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
 <uses-permission android:name="android.permission.MANAGE_EXTERNAL_STORAGE"/>
 <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
 <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"/>
 <application android:label="Calculator" android:icon="@drawable/icon" android:allowBackup="false">
  <activity android:name=".MainActivity" android:exported="true" android:theme="@android:style/Theme.Material.NoActionBar" android:configChanges="orientation|screenSize|keyboardHidden|uiMode">
   <intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter>
  </activity>
  <provider android:name=".VaultProvider" android:authorities="com.my.calc.vault" android:exported="false" android:grantUriPermissions="true"/>
  <service android:name=".CalcTile" android:exported="true" android:label="Calculator" android:icon="@drawable/tile" android:permission="android.permission.BIND_QUICK_SETTINGS_TILE">
   <intent-filter><action android:name="android.service.quicksettings.action.QS_TILE"/></intent-filter>
  </service>
 </application>
</manifest>
EOF

G='M7,4h10a2,2 0,0 1,2 2v12a2,2 0,0 1,-2 2H7a2,2 0,0 1,-2 -2V6a2,2 0,0 1,2 -2z M8,7v3h8V7z M8,12v2h2v-2z M11,12v2h2v-2z M14,12v2h2v-2z M8,15.5v2h2v-2z M11,15.5v2h2v-2z M14,15.5v2h2v-2z'
vec(){ echo "<vector xmlns:android=\"http://schemas.android.com/apk/res/android\" android:width=\"$1\" android:height=\"$1\" android:viewportWidth=\"24\" android:viewportHeight=\"24\">$2<path android:fillColor=\"#FFFFFF\" android:fillType=\"evenOdd\" android:pathData=\"$G\"/></vector>"; }
vec 24dp "" > res/drawable/tile.xml
vec 108dp '<path android:fillColor="#FF6F59" android:pathData="M12,0a12,12 0,1 1,-0.1 0z"/>' > res/drawable/icon.xml

cat > src/MainActivity.java <<'EOF'
package com.my.calc;
import android.app.*;
import android.content.*;
import android.graphics.drawable.Icon;
import android.hardware.biometrics.BiometricPrompt;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.*;
import android.webkit.*;
import android.widget.Toast;
import java.io.*;
import java.lang.reflect.*;
import java.util.*;
import java.util.concurrent.Executor;
import org.json.*;
public class MainActivity extends Activity {
  WebView w; volatile boolean away;
  public void onCreate(Bundle b){
    super.onCreate(b);
    getWindow().setStatusBarColor(0xFF221D52);
    getWindow().setNavigationBarColor(0xFF0F1124);
    w=new WebView(this);
    w.getSettings().setJavaScriptEnabled(true);
    w.getSettings().setDomStorageEnabled(true);
    w.getSettings().setTextZoom(100);
    w.setWebChromeClient(new WebChromeClient());
    w.addJavascriptInterface(this,"Native");
    w.loadUrl("file:///android_asset/index.html");
    setContentView(w);
  }
  void js(final String c){runOnUiThread(new Runnable(){public void run(){w.evaluateJavascript(c,null);}});}
  protected void onResume(){super.onResume();away=false;js("window.resumed&&resumed()");}
  protected void onStop(){super.onStop();if(!away)js("window.lock&&lock()");}
  public void onBackPressed(){
    w.evaluateJavascript("back()",new ValueCallback<String>(){public void onReceiveValue(String v){if(!"true".equals(v))finish();}});
  }
  File ext(){return Environment.getExternalStorageDirectory();}
  File inside(JSONObject o)throws JSONException{return new File(new File(new File(getFilesDir(),"vault"),o.getString("id")),o.getString("name"));}
  SharedPreferences pref(){return getSharedPreferences("v",0);}
  JSONArray list(){try{return new JSONArray(pref().getString("items","[]"));}catch(JSONException e){throw new RuntimeException(e);}}
  void save(JSONArray a){pref().edit().putString("items",a.toString()).commit();}

  void copy(File a,File b)throws IOException{
    if(a.isDirectory()){
      File[] l=a.listFiles();
      if(l==null||!(b.mkdir()||b.isDirectory()))throw new IOException(a.getName());
      for(File c:l)copy(c,new File(b,c.getName()));
    }else{
      InputStream in=new FileInputStream(a);
      try{
        FileOutputStream out=new FileOutputStream(b);
        try{byte[] buf=new byte[65536];int n;while((n=in.read(buf))>0)out.write(buf,0,n);out.getFD().sync();}finally{out.close();}
      }finally{in.close();}
      if(a.length()!=b.length())throw new IOException(a.getName());
    }
    b.setLastModified(a.lastModified());
  }
  void wipe(File f,List<String> s){
    File[] l=f.listFiles();if(l!=null)for(File c:l)wipe(c,s);
    if(f.delete()&&s!=null)s.add(f.getPath());
  }
  void note(File f,List<String> s){s.add(f.getPath());File[] l=f.listFiles();if(l!=null)for(File c:l)note(c,s);}
  static boolean empty(File f){String[] l=f.list();return l!=null&&l.length==0;}
  void move(File from,File to,List<String> s)throws IOException{
    to.getParentFile().mkdirs();
    if(from.isDirectory()&&empty(to))copy(from,to);
    else{
      File tmp=new File(to.getParentFile(),".calc-tmp-"+System.nanoTime());
      try{copy(from,tmp);if(to.exists()||!tmp.renameTo(to))throw new IOException("cannot write "+to.getName());}
      catch(IOException e){wipe(tmp,null);throw e;}
    }
    note(to,s);wipe(from,s);
    if(from.exists()&&!empty(from))throw new IOException("original not fully deleted");
  }
  void set(JSONArray a,JSONObject o,boolean hide,List<String> s)throws Exception{
    File in=inside(o),out=new File(o.getString("orig"));
    if(hide){if(!in.exists()&&out.exists())move(out,in,s);}
    else if(in.exists()){
      if(out.exists()&&!(in.isDirectory()&&empty(out))){
        String n=out.getName();int d=n.lastIndexOf('.');if(d<1||in.isDirectory())d=n.length();
        int i=1;File f;do{f=new File(out.getParentFile(),n.substring(0,d)+" ("+(i++)+")"+n.substring(d));}while(f.exists());
        out=f;o.put("orig",out.getPath());save(a);
      }
      move(in,out,s);
    }
  }
  void add(JSONArray a,File f,List<String> s)throws Exception{
    String p=f.getCanonicalPath()+"/",r=ext().getCanonicalPath()+"/";
    if(!f.exists()||!p.startsWith(r)||p.equals(r)||p.startsWith(r+"Android/"))throw new IOException("this location is not allowed");
    for(int i=a.length()-1;i>=0;i--){
      JSONObject c=a.getJSONObject(i);String q=c.getString("orig")+"/";
      if(p.startsWith(q))throw new IOException("already protected");
      if(q.startsWith(p)){set(a,c,false,s);a.remove(i);save(a);}
    }
    JSONObject o=new JSONObject().put("id",""+System.nanoTime()).put("name",f.getName()).put("orig",new File(p).getPath());
    a.put(o);save(a);
    if(pref().getBoolean("s",false))return;
    try{set(a,o,true,s);}catch(Exception e){if(!inside(o).exists()){a.remove(a.length()-1);save(a);}throw e;}
  }
  @JavascriptInterface public void work(final String op,final String arg){
    new Thread(new Runnable(){public void run(){
      synchronized(MainActivity.class){
        List<String> s=new ArrayList<String>();String err="";
        try{
          JSONArray a=list();
          if(op.equals("add")){
            JSONArray p=new JSONArray(arg);
            for(int i=0;i<p.length();i++){File f=new File(p.getString(i));try{add(a,f,s);}catch(Exception e){err+="\n"+f.getName()+": "+e.getMessage();}}
          }else if(op.equals("suspend")){
            boolean on=arg.equals("1");pref().edit().putBoolean("s",on).commit();
            for(int i=0;i<a.length();i++){JSONObject o=a.getJSONObject(i);try{set(a,o,!on,s);}catch(Exception e){err+="\n"+o.getString("name")+": "+e.getMessage();}}
          }else{
            for(int i=0;i<a.length();i++){JSONObject o=a.getJSONObject(i);if(o.getString("id").equals(arg)){set(a,o,false,s);a.remove(i);save(a);break;}}
          }
        }catch(Exception e){err+=" "+e.getMessage();}
        List<String> pub=new ArrayList<String>();
        for(String x:s)if(x.startsWith(ext().getPath()))pub.add(x);
        if(!pub.isEmpty())MediaScannerConnection.scanFile(MainActivity.this,pub.toArray(new String[0]),null,null);
        js("done("+JSONObject.quote(err.trim())+")");
      }
    }}).start();
  }
  JSONObject info(File f)throws JSONException{return new JSONObject().put("name",f.getName()).put("path",f.getPath()).put("dir",f.isDirectory());}
  @JavascriptInterface public String items(){
    JSONArray r=new JSONArray(),a=list();
    try{for(int i=0;i<a.length();i++){
      JSONObject o=a.getJSONObject(i);File in=inside(o);boolean h=in.exists();
      r.put(info(h?in:new File(o.getString("orig"))).put("id",o.getString("id")).put("hidden",h));
    }}catch(JSONException e){}
    return r.toString();
  }
  @JavascriptInterface public String ls(String path){
    JSONArray r=new JSONArray();File[] l=new File(path).listFiles();
    if(l!=null){
      Arrays.sort(l,new Comparator<File>(){public int compare(File x,File y){
        if(x.isDirectory()!=y.isDirectory())return x.isDirectory()?-1:1;
        return x.getName().compareToIgnoreCase(y.getName());}});
      try{for(File f:l)r.put(info(f));}catch(JSONException e){}
    }
    return r.toString();
  }
  @JavascriptInterface public String root(){return ext().getPath();}
  @JavascriptInterface public boolean suspended(){return pref().getBoolean("s",false);}
  @JavascriptInterface public boolean allowed(){
    if(Build.VERSION.SDK_INT>=30)try{return (Boolean)Environment.class.getMethod("isExternalStorageManager").invoke(null);}catch(Exception e){return false;}
    return checkSelfPermission("android.permission.WRITE_EXTERNAL_STORAGE")==0;
  }
  @JavascriptInterface public void ask(){
    if(Build.VERSION.SDK_INT<30){requestPermissions(new String[]{"android.permission.WRITE_EXTERNAL_STORAGE"},1);return;}
    away=true;
    try{startActivity(new Intent("android.settings.MANAGE_APP_ALL_FILES_ACCESS_PERMISSION",Uri.parse("package:com.my.calc")));}
    catch(Exception e){startActivity(new Intent("android.settings.MANAGE_ALL_FILES_ACCESS_PERMISSION"));}
  }
  @JavascriptInterface public void open(String path){
    Uri u=new Uri.Builder().scheme("content").authority("com.my.calc.vault").path(path).build();
    try{away=true;startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(u,VaultProvider.mime(path)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));}
    catch(Exception e){away=false;}
  }
  @JavascriptInterface public void reset(){
    Intent i=((KeyguardManager)getSystemService("keyguard")).createConfirmDeviceCredentialIntent(null,null);
    if(i!=null){away=true;startActivityForResult(i,2);}
  }
  @JavascriptInterface public void finger(final String why,final String title,final String cancel){
    if(Build.VERSION.SDK_INT<28){js("alert('Android 9+')");return;}
    runOnUiThread(new Runnable(){public void run(){
      Executor ex=getMainExecutor();
      BiometricPrompt p=new BiometricPrompt.Builder(MainActivity.this).setTitle(title)
        .setNegativeButton(cancel,ex,new DialogInterface.OnClickListener(){public void onClick(DialogInterface d,int i){}}).build();
      p.authenticate(new CancellationSignal(),ex,new BiometricPrompt.AuthenticationCallback(){
        public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult r){js("fingerOk("+JSONObject.quote(why)+")");}
        public void onAuthenticationError(int code,CharSequence m){if(code!=5&&code!=10&&code!=13)js("alert("+JSONObject.quote(m.toString())+")");}
      });
    }});
  }
  protected void onActivityResult(int q,int r,Intent d){if(q==2&&r==RESULT_OK)js("pinReset()");}
  @JavascriptInterface public void addTile(final String msg){
    runOnUiThread(new Runnable(){public void run(){
      Toast.makeText(MainActivity.this,msg,Toast.LENGTH_LONG).show();
      if(Build.VERSION.SDK_INT<33) return;
      try{
        Class<?> c=Class.forName("java.util.function.Consumer");
        Object cb=Proxy.newProxyInstance(c.getClassLoader(),new Class<?>[]{c},new InvocationHandler(){
          public Object invoke(Object p,Method m,Object[] a){return null;}});
        Executor ex=new Executor(){public void execute(Runnable r){r.run();}};
        Object bar=getSystemService("statusbar");
        int id=getResources().getIdentifier("tile","drawable",getPackageName());
        bar.getClass().getMethod("requestAddTileService",ComponentName.class,CharSequence.class,Icon.class,Executor.class,c)
          .invoke(bar,new ComponentName(MainActivity.this,CalcTile.class),"Calculator",Icon.createWithResource(MainActivity.this,id),ex,cb);
      }catch(Exception e){}
    }});
  }
}
EOF

cat > src/VaultProvider.java <<'EOF'
package com.my.calc;
import android.content.*;
import android.database.*;
import android.net.Uri;
import android.os.*;
import android.webkit.MimeTypeMap;
import java.io.*;
public class VaultProvider extends ContentProvider {
  public boolean onCreate(){return true;}
  static String mime(String p){
    String t=MimeTypeMap.getSingleton().getMimeTypeFromExtension(p.substring(p.lastIndexOf('.')+1).toLowerCase());
    return t==null?"*/*":t;
  }
  File file(Uri u)throws FileNotFoundException{
    try{
      File f=new File(u.getPath()).getCanonicalFile();String p=f.getPath();
      if(p.startsWith(new File(getContext().getFilesDir(),"vault").getCanonicalPath()+"/")||p.startsWith(Environment.getExternalStorageDirectory().getCanonicalPath()+"/"))return f;
    }catch(IOException e){}
    throw new FileNotFoundException();
  }
  public ParcelFileDescriptor openFile(Uri u,String m)throws FileNotFoundException{return ParcelFileDescriptor.open(file(u),ParcelFileDescriptor.MODE_READ_ONLY);}
  public String getType(Uri u){return mime(u.getPath());}
  public Cursor query(Uri u,String[] p,String s,String[] a,String o){
    MatrixCursor c=new MatrixCursor(new String[]{"_display_name","_size"});
    try{File f=file(u);c.addRow(new Object[]{f.getName(),f.length()});}catch(IOException e){}
    return c;
  }
  public Uri insert(Uri u,ContentValues v){return null;}
  public int delete(Uri u,String s,String[] a){return 0;}
  public int update(Uri u,ContentValues v,String s,String[] a){return 0;}
}
EOF

cat > src/CalcTile.java <<'EOF'
package com.my.calc;
import android.content.Intent;
import android.service.quicksettings.*;
public class CalcTile extends TileService {
  public void onStartListening(){
    Tile t=getQsTile();
    if(t!=null){t.setState(Tile.STATE_INACTIVE);t.updateTile();}
  }
  public void onClick(){
    Runnable open=new Runnable(){public void run(){
      startActivityAndCollapse(new Intent(CalcTile.this,MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
    }};
    if(isLocked()) unlockAndRun(open); else open.run();
  }
}
EOF

cat > assets/index.html <<'EOF'
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<style>
*{box-sizing:border-box;margin:0;padding:0;user-select:none;-webkit-tap-highlight-color:transparent;font-family:sans-serif}
html,body{height:100%}
body{background:radial-gradient(130% 80% at 80% 0,#2b2466,#0f1124 65%);color:#fff;display:flex;flex-direction:column;padding:12px;gap:12px;overflow:hidden}
header,.bar{display:flex;gap:10px;align-items:center}
header{justify-content:flex-end;direction:ltr}
.ic{width:42px;height:42px;border:1px solid #fff2;border-radius:14px;background:#ffffff12;color:#fff;font-size:20px}
#screen{flex:1;min-height:120px;background:linear-gradient(160deg,#ffffff1c,#ffffff08);border:1px solid #ffffff24;border-radius:28px;box-shadow:0 12px 28px #0007;padding:16px 20px;display:flex;flex-direction:column;justify-content:flex-end;direction:ltr;text-align:right}
#expr{font-size:40px;font-weight:300;word-break:break-all;overflow-y:auto}
#out{font-size:24px;color:#8ee8d0;min-height:30px}
.pad{display:grid;gap:10px;direction:ltr;grid-auto-rows:1fr}
#main{grid-template-columns:repeat(4,1fr);flex:2.6}
#sci{grid-template-columns:repeat(5,1fr);display:none}
body.adv #sci{display:grid;flex:1.4}
.pad button{border:0;border-radius:22px;background:#242947;color:#fff;font-size:28px;min-height:0;box-shadow:inset 0 1px #fff2,0 4px 0 #090b18}
.pad button:active{transform:translateY(3px);box-shadow:none}
.pad .op{background:#7257f0}.pad .fn{background:#3a4170;color:#ffc9b5}.pad .eq{background:linear-gradient(135deg,#ff9a5a,#f5517f)}
#sci button{font-size:17px;border-radius:14px;background:#1d4a5c}
#sci button.on{background:#f5517f}
#page{position:fixed;inset:0;background:#12142a;display:none;flex-direction:column;padding:12px;gap:12px}
#page.show{display:flex}
#title{font-size:19px;flex:1}
#extra{font-size:13px;max-width:45%}
input[type=checkbox]{width:20px;height:20px;vertical-align:middle;accent-color:#f5517f}
#list{flex:1;overflow:auto}
.row{display:flex;align-items:center;gap:12px;padding:16px;margin-bottom:9px;border-radius:18px;background:#1f2342}
.row span{flex:1;word-break:break-all;text-align:start}
.chip{background:#7257f0;border-radius:11px;padding:10px 14px;font-size:16px;min-width:52px;text-align:center}
.btn{width:100%;border:0;border-radius:16px;padding:14px;margin-bottom:10px;background:#7257f0;color:#fff;font-size:16px}
.sticky{position:sticky;top:0;background:#12142a}.btn.alt{background:#3a4170}.doc{padding:14px;margin-bottom:9px;border-radius:16px;background:#1f2342;line-height:1.8;text-align:start}
input[type=password]{width:100%;padding:16px;margin-bottom:10px;border-radius:16px;border:1px solid #fff3;background:#1f2342;color:#fff;font-size:22px;text-align:center}
.hint{color:#aab0d8;font-size:13px;padding:8px;text-align:center}
#busy{position:fixed;inset:0;background:#000d;display:none;align-items:center;justify-content:center;padding:30px;text-align:center}
</style></head><body>
<header><button class="ic" id="bh">🕘</button><button class="ic" id="bs">⚙</button></header>
<div id="screen"><div id="expr">0</div><div id="out"></div></div>
<div id="sci" class="pad"></div><div id="main" class="pad"></div>
<div id="page"><div class="bar"><button class="ic" id="bk"></button><b id="title"></b><div id="extra"></div></div><div id="list"></div></div>
<div id="busy"></div>
<script>
//ENGINE
function evaluate(s,deg){
 let i=0,pct=false;const r=deg?Math.PI/180:1;
 const z=x=>Math.abs(x)<1e-14?0:+x.toPrecision(15);
 const F={'sin⁻¹':x=>Math.asin(x)/r,'cos⁻¹':x=>Math.acos(x)/r,'tan⁻¹':x=>Math.atan(x)/r,sin:x=>z(Math.sin(x*r)),cos:x=>z(Math.cos(x*r)),
  tan:x=>{if(Math.abs(Math.cos(x*r))<1e-12)throw 0;return z(Math.tan(x*r))},ln:Math.log,log:Math.log10,'√':Math.sqrt,'∛':Math.cbrt};
 const eat=x=>s.startsWith(x,i)&&(i+=x.length,true);
 const fact=n=>{if(!Number.isInteger(n)||n<0||n>170)throw 0;let a=1;while(n>1)a*=n--;return a};
 function expr(){let v=term();for(;;){const op=eat('+')?1:(eat('−')||eat('-'))?-1:0;if(!op)return v;let b=term();if(pct)b*=v;
  const q=v+op*b;v=Math.abs(q)<Math.max(Math.abs(v),Math.abs(b))*1e-14?0:q}}
 function term(){let v=unary(),one=pct;for(;;){if(eat('×'))v*=unary();else if(eat('÷'))v/=unary();else if(/^[\d.π(e√∛sctl]/.test(s.slice(i)))v*=unary();else{pct=one;return v}one=false}}
 function unary(){return eat('−')||eat('-')?-unary():power()}
 function power(){let v=post();if(eat('^')){v=Math.pow(v,unary());pct=false}return v}
 function post(){let v=prim();pct=false;for(;;){if(eat('%')){v/=100;pct=true;continue}
  if(eat('!'))v=fact(v);else if(eat('²'))v*=v;else if(eat('³'))v=v*v*v;else if(eat('⁻¹'))v=1/v;else return v;pct=false}}
 function prim(){for(const f in F)if(eat(f+'(')){const x=expr();eat(')');return F[f](x)}
  if(eat('(')){const x=expr();eat(')');return x}
  if(eat('π'))return Math.PI;if(eat('e'))return Math.E;
  const m=/^(\d+\.?\d*|\.\d+)(E[+\-]?\d+)?/.exec(s.slice(i));if(!m)throw 0;i+=m[0].length;return +m[0]}
 const v=expr();if(i<s.length||!isFinite(v))throw 0;return v}
const fmt=n=>String(+n.toPrecision(12)).replace(/^-/,'−').replace('e','E');
//END
const $=id=>document.getElementById(id);
let t=[],fresh=false,deg=true,second=false,hist=JSON.parse(localStorage.h||'[]');
function show(msg){const s=t.join('');$('expr').textContent=s||'0';$('expr').style.fontSize=s.length>14?'28px':'40px';
 let o='';if(!fresh&&s)try{o='= '+fmt(evaluate(s,deg))}catch(e){}$('out').textContent=msg||o;$('expr').scrollTop=9999}
function insert(v){
 const op=/^[+−×÷^]$/.test(v),po=/^(%|!|²|³|⁻¹)$/.test(v);
 if(fresh){if(op||po){if(t[0]=='−'&&(po||v=='^'))t=['(',...t,')']}else t=[];fresh=false}
 let l=t[t.length-1]||'';const end=/[\d.)πe%!²³¹]$/.test(l);
 if(po&&!end)return;
 if(op){if(/^[×÷^]$/.test(l)&&v=='−'){t.push(v);return}
  while(/^[+−×÷^]$/.test(t[t.length-1]||''))t.pop();l=t[t.length-1]||'';
  if(v!='−'){if(l.endsWith('('))return;if(!l)t.push('0')}}
 const num=(t.join('').match(/[\d.]*$/)||[''])[0];
 if(v=='.'){if(num.includes('.'))return;if(!num){if(end)t.push('×');t.push('0')}}
 if(/^\d$/.test(v)&&/[)πe%!²³¹]$/.test(l))t.push('×');
 if(v=='10^('&&end)t.push('×');
 t.push(v)}
function press(v){let msg='';
 if(v=='AC'){t=[];fresh=false}
 else if(v=='⌫'){if(fresh)t=[];else t.pop();fresh=false}
 else if(v=='='){if(t.length)try{const s=t.join(''),a=fmt(evaluate(s,deg));hist=[[s,a],...hist].slice(0,30);localStorage.h=JSON.stringify(hist);t=[...a];fresh=true;msg=s+' ='}catch(e){msg=T('bad')}}
 else if(v=='±'){let i=t.length;while(i&&/^[\d.]$/.test(t[i-1]))i--;
  if(i<t.length){if(t[i-1]=='−'&&(i==1||/[+−×÷^(]$/.test(t[i-2])))t.splice(i-1,1);else t.splice(i,0,'−');fresh=false}}
 else insert(v);
 show(msg)}
function key(box,label,fn,cls){const b=document.createElement('button');b.textContent=label;b.className=cls||'';
 b.onclick=()=>{navigator.vibrate&&navigator.vibrate(10);fn(b)};$(box).appendChild(b)}
['AC','⌫','%','÷','7','8','9','×','4','5','6','−','1','2','3','+','±','0','.','='].forEach(k=>key('main',k,()=>press(k),k=='='?'eq':'÷×−+'.includes(k)?'op':/AC|⌫|%/.test(k)?'fn':''));
function sci(){$('sci').innerHTML='';const a=second;
 key('sci','2nd',()=>{second=!second;sci()},a?'on':'');
 [['sin','sin('],['cos','cos('],['tan','tan(']].forEach(([n,v])=>key('sci',a?n+'⁻¹':n,()=>press(a?n+'⁻¹(':v)));
 key('sci',deg?'DEG':'RAD',()=>{deg=!deg;sci();show()});
 (a?[['eˣ','e^('],['10ˣ','10^('],['∛','∛('],['x³','³'],['1/x','⁻¹']]:[['ln','ln('],['log','log('],['√','√('],['x²','²'],['n!','!']]).forEach(([n,v])=>key('sci',n,()=>press(v)));
 [['xʸ','^'],['(','('],[')',')'],['π','π'],['e','e']].forEach(([n,v])=>key('sci',n,()=>press(v)))}
const S={
en:{info:'Info',sec:'Password & fingerprint',cur:'Current number',nw:'New number (4+ digits)',rep:'Repeat new number',change:'Change number',wrong:'Wrong current number',mismatch:'New numbers must match (4+ digits)',changed:'Number changed',finger:'Unlock with fingerprint',delPin:'Remove number with fingerprint',removed:'Number removed. Use your fingerprint to enter.',cancel:'Cancel',addThis:'Add this folder',pickHint:'Tap ☐ next to items, or open a folder and press “Add this folder”.',storage:'Phone storage',
infoText:['➕ ADD: tap ☐ next to files or folders, or open a folder and press “Add this folder”.','🔒 Added items move into the app’s private space. File managers, Gallery and other apps cannot see them. Tap an item to open it.','↩️ Unhide returns an item to its original place and removes it from the list.','☑ Suspend protection: items stay listed but go back to their places and are visible everywhere. Untick to hide them again.','👆 Enter with your number or a fingerprint. Any fingerprint enrolled on this phone works.','⚠️ Uninstalling the app or clearing its data permanently deletes hidden items. They are not encrypted (a rooted phone can read them). Cloud copies are not removed. Moving needs free space. The Android folder cannot be added.'],set:'Settings',lang:'Language',sci:'Scientific mode',on:'On',off:'Off',tile:'Add to quick settings',tileMsg:'Open quick settings, tap Edit and drag Calculator',hist:'History',empty:'No calculations yet',bad:'Invalid expression',pin:'Enter your favorite number',newPin:'Choose a number (4+ digits)',again:'Type it again',ok:'OK',saved:'Saved 👍',vault:'Hidden Folder',perm:'Allow “All files access”',sus:'Suspend protection',out:'Unhide',sure:'Restore and remove from protection?',warn:'⚠️ Uninstalling the app or clearing its data permanently deletes hidden files.',busy:'Moving files… keep the app open',fail:'Not completed for'},
fa:{info:'راهنما',sec:'رمز و اثر انگشت',cur:'عدد فعلی',nw:'عدد جدید (حداقل ۴ رقم)',rep:'تکرار عدد جدید',change:'تغییر رمز',wrong:'عدد فعلی اشتباه است',mismatch:'دو عدد جدید باید یکسان و حداقل ۴ رقم باشند',changed:'رمز تغییر کرد',finger:'ورود با اثر انگشت',delPin:'حذف رمز با اثر انگشت',removed:'رمز حذف شد. با اثر انگشت وارد شوید.',cancel:'انصراف',addThis:'افزودن همین پوشه',pickHint:'کنار موارد روی ☐ بزنید، یا وارد پوشه شوید و «افزودن همین پوشه» را بزنید.',storage:'حافظه گوشی',
infoText:['➕ ADD: کنار فایل یا پوشه روی ☐ بزنید، یا وارد پوشه شوید و «افزودن همین پوشه» را بزنید.','🔒 موارد اضافه‌شده به فضای خصوصی برنامه منتقل می‌شوند و فایل منیجر، گالری و برنامه‌های دیگر آن‌ها را نمی‌بینند. برای باز کردن روی آن بزنید.','↩️ «خارج کردن» مورد را به محل اصلی برمی‌گرداند و از فهرست حذف می‌کند.','☑ «تعلیق حفاظت»: موارد در فهرست می‌مانند ولی به محل اصلی برمی‌گردند و همه‌جا دیده می‌شوند. با برداشتن تیک دوباره مخفی می‌شوند.','👆 ورود با عدد یا اثر انگشت. هر اثر انگشتی که در گوشی ثبت شده کار می‌کند.','⚠️ حذف برنامه یا پاک‌کردن داده‌ها، موارد مخفی را برای همیشه حذف می‌کند. فایل‌ها رمزنگاری نمی‌شوند (روی گوشی روت‌شده خوانده می‌شوند). نسخه‌های ابری حذف نمی‌شوند. انتقال به فضای خالی نیاز دارد. پوشه Android قابل افزودن نیست.'],set:'تنظیمات',lang:'زبان',sci:'ماشین حساب مهندسی',on:'روشن',off:'خاموش',tile:'افزودن به پنل سریع',tileMsg:'پنل سریع را باز کنید، Edit را بزنید و ماشین حساب را بالا بکشید',hist:'تاریخچه',empty:'هنوز محاسبه‌ای نیست',bad:'عبارت نامعتبر است',pin:'عدد مورد علاقه‌تان را وارد کنید',newPin:'یک عدد انتخاب کنید (حداقل ۴ رقم)',again:'دوباره وارد کنید',ok:'تأیید',saved:'ذخیره شد 👍',vault:'پوشه مخفی',perm:'اجازه «دسترسی به همه فایل‌ها» را بدهید',sus:'تعلیق حفاظت',out:'خارج کردن',sure:'فایل برگردانده و از حفاظت خارج شود؟',warn:'⚠️ حذف برنامه یا پاک‌کردن داده‌های آن، فایل‌های مخفی را برای همیشه حذف می‌کند.',busy:'در حال انتقال… برنامه را نبندید',fail:'انجام نشد برای'}};
let lang=localStorage.lang||'en',stack=[],sel=new Set(),first='',busy=false;
const T=k=>S[lang][k];
function el(tag,text,cls,on){const e=document.createElement(tag);if(text)e.textContent=text;if(cls)e.className=cls;if(on)e.onclick=on;return e}
function row(text,chip,act,chipAct){const r=el('div','','row',act),s=el('span',text);s.dir='auto';r.appendChild(s);
 if(chip)r.appendChild(el('b',chip,'chip',chipAct&&(e=>{e.stopPropagation();chipAct()})));$('list').appendChild(r);return r}
function add(e){$('list').appendChild(e);return e}
function head(x){$('title').textContent=x}
function render(){const f=stack[stack.length-1];$('page').className=f?'show':'';$('list').innerHTML='';$('extra').innerHTML='';if(f)f()}
function go(f){stack.push(f);render()}
function back(){if(busy)return true;if(!stack.length)return false;stack.pop();first='';render();return true}
function lock(){stack=[];first='';render()}
function resumed(){render()}
function look(){document.documentElement.dir=lang=='fa'?'rtl':'ltr';$('bk').textContent=lang=='fa'?'→':'←';document.body.classList.toggle('adv',!!localStorage.adv)}
function settings(){head(T('set'));
 row('🌐 '+T('lang'),lang=='fa'?'English':'فارسی',()=>{lang=lang=='fa'?'en':'fa';localStorage.lang=lang;look();render()});
 row('📐 '+T('sci'),localStorage.adv?T('on'):T('off'),()=>{localStorage.adv=localStorage.adv?'':'1';look();render()});
 row('📌 '+T('tile'),'+',()=>Native.addTile(T('tileMsg')));
 row('⭐ Favorite Number','★',()=>go(gate))}
function input(ph){const i=el('input');i.type='password';i.inputMode='numeric';i.placeholder=ph;return add(i)}
const scan=(w,k)=>Native.finger(w,T(k),T('cancel'));
function gate(){head('Favorite Number');const p=localStorage.pin;
 if(p!=='-'){const i=input(p?T('pin'):T('newPin'));
  add(el('button',T('ok'),'btn',()=>{const v=i.value;i.value='';if(!/^\d{4,}$/.test(v))return;
   if(!localStorage.pin){if(first!==v){first=v;i.placeholder=T('again');return}localStorage.pin=v}
   if(v===localStorage.pin){stack.pop();go(vault)}else alert(T('saved'))}))}
 add(el('button','👆 '+T('finger'),'btn alt',()=>scan('in','finger')));
 if(p&&p!=='-')add(el('button',T('delPin'),'btn alt',()=>scan('del','delPin')));
 add(el('p','?','hint',()=>Native.reset()))}
function fingerOk(w){if(w==='del'){localStorage.pin='-';alert(T('removed'))}else{first='';stack=[settings,vault]}render()}
function secPage(){head(T('sec'));const has=localStorage.pin&&localStorage.pin!=='-';
 const o=has&&input(T('cur')),n=input(T('nw')),m=input(T('rep'));
 add(el('button',T('change'),'btn',()=>{if(has&&o.value!==localStorage.pin)return alert(T('wrong'));
  if(!/^\d{4,}$/.test(n.value)||n.value!==m.value)return alert(T('mismatch'));localStorage.pin=n.value;alert(T('changed'));back()}));
 if(has)add(el('button',T('delPin'),'btn alt',()=>scan('del','delPin')))}
function infoPage(){head(T('info'));T('infoText').forEach(x=>add(el('p',x,'doc')))}
function pinReset(){localStorage.pin='';first='';stack=[settings,gate];render()}
function run(op,arg){busy=true;$('busy').textContent=T('busy');$('busy').style.display='flex';Native.work(op,arg)}
function done(err){busy=false;$('busy').style.display='none';render();if(err)alert(T('fail')+': '+err)}
const icon=x=>(x.dir?'📁 ':'📄 ')+x.name;
const view=x=>x.dir?go(()=>browse(x)):Native.open(x.path);
function browse(d){head(d.name);JSON.parse(Native.ls(d.path)).forEach(x=>row(icon(x),'',()=>view(x)))}
function vault(){head(T('vault'));
 row('ℹ️ '+T('info'),'›',()=>go(infoPage));row('🔑 '+T('sec'),'›',()=>go(secPage));
 if(!Native.allowed()){row('⚠️ '+T('perm'),T('ok'),()=>Native.ask());return}
 const l=el('label'),c=el('input');c.type='checkbox';c.checked=Native.suspended();c.onchange=()=>run('suspend',c.checked?'1':'');l.append(c,' '+T('sus'));$('extra').appendChild(l);
 add(el('button','＋ ADD','btn',()=>{sel=new Set();const p=Native.root();go(()=>pick(p))}));
 JSON.parse(Native.items()).forEach(x=>row(icon(x)+(x.hidden?' 🔒':' 👁'),T('out'),()=>view(x),()=>{if(confirm(T('sure')))run('release',x.id)}));
 add(el('p',T('warn'),'hint'))}
function pick(dir){const top=dir===Native.root();head(top?T('storage'):dir.split('/').pop());
 const send=p=>{while(stack.length&&stack[stack.length-1]!==vault)stack.pop();run('add',JSON.stringify(p))};
 const bar=add(el('div','','sticky')),b=el('button','','btn',()=>sel.size?send([...sel]):alert(T('pickHint')));bar.appendChild(b);
 if(!top)bar.appendChild(el('button','📁 '+T('addThis'),'btn alt',()=>{if(confirm(T('addThis')+'?'))send([dir])}));
 const up=()=>b.textContent='ADD ('+sel.size+')';up();
 JSON.parse(Native.ls(dir)).forEach(x=>{const mark=()=>sel.has(x.path)?'✅':'☐';
  const tog=()=>{sel.has(x.path)?sel.delete(x.path):sel.add(x.path);r.lastChild.textContent=mark();up()};
  const r=row(icon(x),mark(),x.dir?()=>go(()=>pick(x.path)):tog,tog)})}
function histPage(){head(T('hist'));if(!hist.length)row(T('empty'));
 hist.forEach(([s,a])=>row(s+' = '+a,'',()=>{if(fresh){t=[];fresh=false}t.push(t.length?'('+a+')':a);lock();show()}))}
$('bs').onclick=()=>go(settings);$('bh').onclick=()=>go(histPage);$('bk').onclick=back;
sci();look();show();
</script></body></html>
EOF

aapt2 compile --dir res -o res.zip
aapt2 link -o base.apk -I "$J" --manifest AndroidManifest.xml --min-sdk-version 24 --target-sdk-version 33 -A assets res.zip
javac -parameters --release 8 -encoding utf-8 -classpath "$J" -d obj src/*.java
d8 --min-api 24 --lib "$J" --output . $(find obj -name '*.class')
zip -q base.apk classes.dex
if command -v zipalign >/dev/null; then zipalign -f 4 base.apk aligned.apk; else cp base.apk aligned.apk; fi
K="$HOME/calc.keystore"
[ -f "$K" ] || keytool -genkeypair -keystore "$K" -storepass android -keypass android -alias calc -keyalg RSA -keysize 2048 -validity 10000 -dname CN=Calc
apksigner sign --ks "$K" --ks-pass pass:android --out Calculator.apk aligned.apk
[ -d "$HOME/storage/downloads" ] || { termux-setup-storage; sleep 8; }
cp Calculator.apk "$HOME/storage/downloads/"
echo "✅ ساخته شد: Download/Calculator.apk"
