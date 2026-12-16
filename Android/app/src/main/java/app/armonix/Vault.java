package app.armonix;
import android.content.Context;
import android.security.keystore.*;
import org.json.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import android.util.Base64;

final class Vault {
    private final Context context;
    Vault(Context c){context=c;}
    private SecretKey key() throws Exception {
        KeyStore ks=KeyStore.getInstance("AndroidKeyStore");ks.load(null);
        if(!ks.containsAlias("armonix.profiles")){
            KeyGenerator gen=KeyGenerator.getInstance("AES","AndroidKeyStore");gen.init(new KeyGenParameterSpec.Builder("armonix.profiles",KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT).setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());gen.generateKey();
        }return (SecretKey)ks.getKey("armonix.profiles",null);
    }
    synchronized JSONArray load() throws Exception {
        String saved=context.getSharedPreferences("vault",0).getString("profiles",null);if(saved==null)return new JSONArray();String[] parts=saved.split(":");
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");cipher.init(Cipher.DECRYPT_MODE,key(),new GCMParameterSpec(128,Base64.decode(parts[0],0)));return new JSONArray(new String(cipher.doFinal(Base64.decode(parts[1],0)),StandardCharsets.UTF_8));
    }
    synchronized void save(JSONArray profiles) throws Exception {
        Cipher c=Cipher.getInstance("AES/GCM/NoPadding");c.init(Cipher.ENCRYPT_MODE,key());String data=Base64.encodeToString(c.getIV(),Base64.NO_WRAP)+":"+Base64.encodeToString(c.doFinal(profiles.toString().getBytes(StandardCharsets.UTF_8)),Base64.NO_WRAP);
        if(!context.getSharedPreferences("vault",0).edit().putString("profiles",data).commit())throw new Exception("Could not save profiles");
    }
}
