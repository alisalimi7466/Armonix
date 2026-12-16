package app.armonix;

import org.json.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Deliberately reconstruct runtime config; never execute arbitrary imported inbounds or logs. */
public final class ProfileParser {
    static JSONObject obj(Object... pairs) throws JSONException {
        JSONObject o = new JSONObject(); for(int i=0;i<pairs.length;i+=2)o.put((String)pairs[i],pairs[i+1]); return o;
    }
    static String decode(String s) { try { return URLDecoder.decode(s.replace("+","%2B"),"UTF-8"); } catch (java.io.UnsupportedEncodingException e) { throw new IllegalStateException(e); } }
    static String name(String source) {
        try { if(source.trim().startsWith("{")) return new JSONObject(source).optString("remarks","Xray JSON");
            String fragment=new URI(source.trim()).getRawFragment();return fragment==null?"Armonix server":decode(fragment);
        } catch(Exception e){return "Armonix server";}
    }
    public static JSONObject outbound(String source) throws Exception {
        source=source.trim(); if(source.length()>2097152)throw new Exception("Config too large");
        JSONObject out;
        if(source.startsWith("{")) {
            JSONObject root=new JSONObject(source); JSONArray outs=root.getJSONArray("outbounds"); out=null;
            for(int i=0;i<outs.length();i++){JSONObject x=outs.getJSONObject(i);if(Set.of("vless","vmess","trojan","shadowsocks").contains(x.optString("protocol"))){out=new JSONObject(x.toString());break;}}
            if(out==null)throw new Exception("No supported proxy outbound");
        } else {
            URI uri=new URI(source);String protocol=uri.getScheme();
            if(!Set.of("vless","trojan").contains(protocol))throw new Exception("Use VLESS, Trojan or full Xray JSON");
            String host=uri.getHost();int port=uri.getPort();if(host==null||port<1||port>65535||uri.getRawUserInfo()==null)throw new Exception("Invalid server address");
            Map<String,String> q=new HashMap<>();if(uri.getRawQuery()!=null) for(String part:uri.getRawQuery().split("&")){String[] p=part.split("=",2);q.put(decode(p[0]),p.length>1?decode(p[1]):"");}
            if("1".equals(q.get("allowInsecure"))||"true".equalsIgnoreCase(q.get("allowInsecure")))throw new Exception("Insecure TLS is not allowed");
            String secret=decode(uri.getRawUserInfo());JSONObject settings;
            if(protocol.equals("vless")) { UUID.fromString(secret);JSONObject user=obj("id",secret,"encryption",q.getOrDefault("encryption","none"));if(q.containsKey("flow"))user.put("flow",q.get("flow"));settings=obj("vnext",new JSONArray().put(obj("address",host,"port",port,"users",new JSONArray().put(user)))); }
            else settings=obj("servers",new JSONArray().put(obj("address",host,"port",port,"password",secret)));
            String type=q.getOrDefault("type","tcp"),security=q.getOrDefault("security",protocol.equals("trojan")?"tls":"none");
            if(!Set.of("tcp","raw","ws","grpc","xhttp","httpupgrade").contains(type)||!Set.of("none","tls","reality").contains(security))throw new Exception("Unsupported transport");
            JSONObject stream=obj("network",type,"security",security);
            if(!security.equals("none")) {
                JSONObject tls=obj("serverName",q.getOrDefault("sni",host),"fingerprint",q.getOrDefault("fp","chrome"));
                if(q.containsKey("alpn"))tls.put("alpn",new JSONArray(Arrays.asList(q.get("alpn").split(","))));
                if(security.equals("reality")){tls.put("publicKey",q.getOrDefault("pbk",""));tls.put("shortId",q.getOrDefault("sid",""));}
                stream.put(security+"Settings",tls);
            }
            if(type.equals("ws"))stream.put("wsSettings",obj("path",q.getOrDefault("path","/"),"headers",obj("Host",q.getOrDefault("host",host))));
            if(type.equals("grpc"))stream.put("grpcSettings",obj("serviceName",q.getOrDefault("serviceName","")));
            if(type.equals("xhttp"))stream.put("xhttpSettings",obj("path",q.getOrDefault("path","/"),"host",q.getOrDefault("host",host),"mode",q.getOrDefault("mode","auto")));
            if(type.equals("httpupgrade"))stream.put("httpupgradeSettings",obj("path",q.getOrDefault("path","/"),"host",q.getOrDefault("host",host)));
            out=obj("protocol",protocol,"settings",settings,"streamSettings",stream);
        }
        validate(out); out.put("tag","proxy");out.remove("proxySettings");out.remove("dialerProxy");
        JSONObject stream=out.optJSONObject("streamSettings");if(stream!=null)stream.remove("sockopt");
        return out;
    }
    static void validate(Object v) throws Exception {
        if(v instanceof JSONObject o) { for(Iterator<String> it=o.keys();it.hasNext();){String k=it.next();Object x=o.get(k);String lower=k.toLowerCase(Locale.ROOT);
            if(Set.of("allowinsecure","allowinsecureifpinnedpeercert").contains(lower)&&!Boolean.FALSE.equals(x))throw new Exception("Insecure TLS rejected");
            if(lower.contains("file")||lower.contains("script")||lower.equals("lua")||lower.equals("sockopt")||lower.equals("dialerproxy")||lower.equals("proxysettings"))throw new Exception("Unsafe or unsupported config option");validate(x);}
        }else if(v instanceof JSONArray a){for(int i=0;i<a.length();i++)validate(a.get(i));}
    }
    static String config(String source, boolean tun, String dns) throws Exception {
        JSONObject root=obj("log",obj("loglevel","none"),"outbounds",new JSONArray().put(outbound(source)),"stats",new JSONObject(),"policy",obj("system",obj("statsOutboundUplink",true,"statsOutboundDownlink",true)),"dns",obj("servers",new JSONArray().put(dns)));
        root.put("inbounds",tun?new JSONArray().put(obj("tag","tun","protocol","tun","settings",obj("name","armonix","MTU",1280))):new JSONArray());
        return root.toString();
    }
    public static List<String> subscription(String text) throws Exception {
        text=text.trim();if(text.startsWith("<"))throw new Exception("Subscription returned HTML");
        if(!text.startsWith("{")&&!text.startsWith("[")&&!text.contains("://"))text=new String(Base64.getMimeDecoder().decode(text),StandardCharsets.UTF_8).trim();
        List<String> list=new ArrayList<>();
        if(text.startsWith("[")){JSONArray a=new JSONArray(text);for(int i=0;i<a.length();i++)list.add(a.getJSONObject(i).toString());}
        else if(text.startsWith("{"))list.add(text);else list.addAll(Arrays.asList(text.split("\\R")));
        LinkedHashSet<String> valid=new LinkedHashSet<>();for(String s:list){if(valid.size()>=1000)throw new Exception("Too many profiles");s=s.trim();if(s.isEmpty())continue;try{outbound(s);valid.add(s);}catch(Exception ignored){}}
        if(valid.isEmpty())throw new Exception("No supported profiles. Use VLESS, Trojan or Xray JSON.");return new ArrayList<>(valid);
    }
}
