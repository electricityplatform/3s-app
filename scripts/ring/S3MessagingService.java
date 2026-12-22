package __PACKAGE__;

import androidx.annotation.NonNull;
import com.capacitorjs.plugins.pushnotifications.MessagingService;
import com.google.firebase.messaging.RemoteMessage;
import java.util.Map;

public class S3MessagingService extends MessagingService {
    @Override
    public void onMessageReceived(@NonNull RemoteMessage msg) {
        Map<String, String> d = msg.getData();
        if ("1".equals(d.get("stop"))) {
            RingService.stopFor(this, d.get("notif_id"));
            return;
        }
        super.onMessageReceived(msg); // عشان الجرس يتحدث والتطبيق مفتوح
        if ("1".equals(d.get("ring"))) RingService.start(this, d);
    }
}
