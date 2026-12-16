package app.armonix;
import org.junit.Test;
import static org.junit.Assert.*;
import java.util.Base64;
import java.nio.charset.StandardCharsets;

public class ProfileParserTest {
    final String link="vless://11111111-1111-4111-8111-111111111111@example.com:443?security=tls&sni=example.com&type=ws&path=%2Ftest#%F0%9F%87%A9%F0%9F%87%AA%20Berlin";
    @Test public void linksPreserveTransportAndFlag()throws Exception{
        var out=ProfileParser.outbound(link);assertEquals("vless",out.getString("protocol"));assertEquals("/test",out.getJSONObject("streamSettings").getJSONObject("wsSettings").getString("path"));assertTrue(ProfileParser.name(link).startsWith("🇩🇪"));
    }
    @Test public void base64SubscriptionsDeduplicate()throws Exception{
        String b=Base64.getEncoder().encodeToString((link+"\n"+link+"\nss://unsupported").getBytes(StandardCharsets.UTF_8));assertEquals(1,ProfileParser.subscription(b).size());
    }
    @Test public void runtimeDiscardsImportedLocalListeners()throws Exception{
        String input="{\"inbounds\":[{\"listen\":\"0.0.0.0\",\"port\":8080}],\"log\":{\"access\":\"/tmp/leak\"},\"outbounds\":["+ProfileParser.outbound(link)+"]}";
        String cfg=ProfileParser.config(input,true,"1.1.1.1");assertFalse(cfg.contains("8080"));assertFalse(cfg.contains("/tmp/leak"));assertTrue(cfg.contains("tun"));
    }
    @Test public void insecureTLSRejected()throws Exception{
        try{ProfileParser.outbound(link+"&allowInsecure=1");}catch(Exception ignored){}
        try{ProfileParser.outbound(link.replace("security=tls","security=tls&allowInsecure=1"));fail();}catch(Exception expected){}
        try{ProfileParser.subscription("<html>login</html>");fail();}catch(Exception expected){}
    }
}
