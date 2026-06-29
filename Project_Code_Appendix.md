# Raspberry Pi Code

## pi_main.py

```python
import time, threading, os, subprocess, tempfile, pickle, requests, socket, struct, concurrent.futures
from queue import Queue, Empty

import cv2
import numpy as np
from picamera2 import Picamera2
import RPi.GPIO as GPIO
import pytesseract
from ultralytics import YOLO
from gtts import gTTS
import speech_recognition as sr
import serial

# ================= GPIO =================
BTN_YOLO = 17
BTN_OCR  = 27
BTN_FACE = 22
BTN_NAV  = 23
BTN_SOS  = 24

# ================= GLOBAL =================
W, H = 1280, 720
TARGET_FPS = 5
QUEUE_MAX = 1

SOS_CONTACT_NUMBER = "+919526479706"

mode = "yolo"
mode_lock = threading.Lock()
stop_event = threading.Event()
audio_lock = threading.Lock()

video_queue = Queue(maxsize=2)
command_queue = Queue()

# ================= CONNECTED CLIENTS LIST =================
command_clients = []

# ================= TCP SERVERS =================
def start_command_server(host='0.0.0.0', port=5000):
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        server.bind((host, port))
        server.listen()
        print(f"[CMD] Listening on {port}")
    except Exception as e:
        print(f"[CMD] Error: {e}")
        return

    while not stop_event.is_set():
        try:
            server.settimeout(1.0)
            client, addr = server.accept()
            print(f"[CMD] Connected: {addr}")
            command_clients.append(client)
            threading.Thread(target=handle_command_client, args=(client,), daemon=True).start()
        except socket.timeout:
            continue
        except Exception as e:
            print(f"[CMD] Accept Error: {e}")

def handle_command_client(client):
    try:
        while not stop_event.is_set():
            data = client.recv(1024)
            if not data: break
            msg = data.decode('utf-8').strip()
            print(f"[CMD] Received: {msg}")
            
            if msg.startswith("MODE:"):
                new_mode = msg.split(":")[1].lower()
                set_mode(new_mode)
                client.send(f"Mode changed to {new_mode}".encode('utf-8'))
            elif msg == "SOS":
                print("[CMD] Received SOS from App!")
                speak_espeak("Alert received from App")
                client.send(b"SOS ACK")
            else:
                client.send(f"Echo: {msg}".encode('utf-8'))
    except Exception as e:
        print(f"[CMD] Client Error: {e}")
    finally:
        client.close()
        if client in command_clients:
            command_clients.remove(client)

def broadcast_command(msg):
    for c in command_clients:
        try:
            c.send(f"{msg}".encode('utf-8'))
        except:
            pass

def start_video_server(host='0.0.0.0', port=5001):
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        server.bind((host, port))
        server.listen()
        print(f"[VIDEO] Listening on {port}")
    except Exception as e:
        print(f"[VIDEO] Error: {e}")
        return

    while not stop_event.is_set():
        try:
            server.settimeout(1.0)
            client, addr = server.accept()
            print(f"[VIDEO] Streaming to {addr}")
            handle_video_client(client)
        except socket.timeout:
            continue
        except Exception as e:
            print(f"[VIDEO] Accept Error: {e}")

def handle_video_client(client):
    try:
        while not stop_event.is_set():
            try:
                frame = video_queue.get(timeout=1.0)
            except Empty:
                continue
            
            _, buffer = cv2.imencode('.jpg', frame, [cv2.IMWRITE_JPEG_QUALITY, 50])
            data = buffer.tobytes()
            
            size = len(data)
            client.sendall(struct.pack(">L", size) + data)
            
    except (ConnectionResetError, BrokenPipeError):
        print("[VIDEO] Client disconnected")
    except Exception as e:
        print(f"[VIDEO] Stream Error: {e}")
    finally:
        client.close()

# ================= AUDIO SERVER =================
def start_audio_server(host='0.0.0.0', port=5002):
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        server.bind((host, port))
        server.listen()
        print(f"[AUDIO] Listening on {port}")
    except Exception as e:
        print(f"[AUDIO] Error: {e}")
        return

    while not stop_event.is_set():
        try:
            server.settimeout(1.0)
            client, addr = server.accept()
            print(f"[AUDIO] Receiving from {addr}")
            threading.Thread(target=handle_audio_client, args=(client,), daemon=True).start()
        except socket.timeout:
            continue
        except Exception as e:
            print(f"[AUDIO] Accept Error: {e}")

def handle_audio_client(client):
    try:
        proc = subprocess.Popen(
            ["aplay", "-r", "16000", "-f", "S16_LE", "-c", "1"],
            stdin=subprocess.PIPE,
            stderr=subprocess.DEVNULL
        )
        
        while not stop_event.is_set():
            data = client.recv(4096)
            if not data: break
            
            try:
                proc.stdin.write(data)
            except BrokenPipeError:
                break
                
    except Exception as e:
        print(f"[AUDIO] Stream Error: {e}")
    finally:
        client.close()
        if proc:
            proc.terminate()
            proc.wait()

# ================= GPS =================
def parse_nmea_coord(val, direction):
    """
    Parses NMEA coordinate format (DDMM.MMMM) to Decimal Degrees (DD.DDDD).
    val: string like "3742.796"
    direction: "N", "S", "E", or "W"
    """
    if not val:
        return 0.0
    
    dot_idx = val.find('.')
    if dot_idx == -1:
        return 0.0

    
    degrees_len = dot_idx - 2
    if degrees_len < 0:
        return 0.0
        
    degrees = float(val[:degrees_len])
    minutes = float(val[degrees_len:])
    
    decimal = degrees + (minutes / 60.0)
    
    if direction in ['S', 'W']:
        decimal = -decimal
        
    return decimal

def gps_thread():
    print("[GPS] No hardware GPS module detected. Starting IP-based Geolocation Fallback...")
    while not stop_event.is_set():
        try:
            res = requests.get("http://ip-api.com/json/", timeout=5)
            if res.status_code == 200:
                data = res.json()
                if data.get("status") == "success":
                    lat = data.get("lat", 0.0)
                    lon = data.get("lon", 0.0)
                    
                    if lat != 0.0 and lon != 0.0:
                        msg = f"LOCATION:{lat:.6f},{lon:.6f}"
                        broadcast_command(msg)
                        
                        for _ in range(60):
                            if stop_event.is_set():
                                break
                            time.sleep(1)
                        continue
                        
            time.sleep(10)
        except Exception as e:
            print(f"[GPS] IP Geolocation Error: {e}")
            for _ in range(10):
                if stop_event.is_set():
                    break
                time.sleep(1)

# ================= AUDIO =================
def speak_espeak(text):
    if not text:
        return
    with audio_lock:
        subprocess.Popen(
            ["espeak", "-s", "165", "-a", "180", text],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL
        )

def speak_gtts(text):
    if not text:
        return
    with audio_lock:
        with tempfile.NamedTemporaryFile(delete=False, suffix=".mp3") as f:
            gTTS(text=text, lang="en").save(f.name)
            subprocess.run(
                ["mpg123", "-q", f.name],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL
            )
            os.remove(f.name)

# ================= CAMERA =================
class CameraThread(threading.Thread):
    def __init__(self, q):
        super().__init__(daemon=True)
        self.q = q
        self.cam = Picamera2()
        self.cam.configure(
            self.cam.create_preview_configuration(
                main={"format": "RGB888", "size": (W, H)}
            )
        )
    def run(self):
        self.cam.start()
        time.sleep(0.5)
        while not stop_event.is_set():
            frame = self.cam.capture_array()
            
            if self.q.full():
                self.q.get_nowait()
            self.q.put_nowait(frame)

            if not video_queue.full():
                small = cv2.resize(frame, (640, 360))
                video_queue.put_nowait(small)
                
        self.cam.stop()

def set_mode(m):
    global mode
    with mode_lock:
        mode = m
    print(f"[MODE] -> {m}")

def send_sos():
    print(f"[SOS] Button Pressed! Sending Alert to {len(command_clients)} clients...")
    speak_espeak("SOS Alert Sent")
    broadcast_command(f"SOS:{SOS_CONTACT_NUMBER}")

def gpio_setup():
    GPIO.setmode(GPIO.BCM)
    for b in [BTN_YOLO, BTN_OCR, BTN_FACE, BTN_NAV, BTN_SOS]:
        GPIO.setup(b, GPIO.IN, pull_up_down=GPIO.PUD_UP)

    GPIO.add_event_detect(BTN_YOLO, GPIO.FALLING, lambda x: set_mode("yolo"), 300)
    GPIO.add_event_detect(BTN_OCR,  GPIO.FALLING, lambda x: set_mode("ocr"),  300)
    GPIO.add_event_detect(BTN_FACE, GPIO.FALLING, lambda x: set_mode("face"), 300)
    GPIO.add_event_detect(BTN_NAV,  GPIO.FALLING, lambda x: set_mode("nav"),  300)
    GPIO.add_event_detect(BTN_SOS,  GPIO.FALLING, lambda x: send_sos(),       300)

# ================= LOAD MODELS =================
yolo = YOLO("yolov8n.pt")

face_model = cv2.face.LBPHFaceRecognizer_create()
face_model.read("lbph_model.yml")

with open("labels.pkl", "rb") as f:
    label_map = pickle.load(f)

face_cascade = cv2.CascadeClassifier(
    cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
)

# ================= NAVIGATION =================
ROUTE_API = "https://routes.googleapis.com/directions/v2:computeRoutes"
API_KEY = "AIzaSyCSUJTReLDLxTagtXt6g10khXhi5eTURyM"

HEADERS = {
    "Content-Type": "application/json",
    "X-Goog-Api-Key": API_KEY,
    "X-Goog-FieldMask": "routes.legs.steps.navigationInstruction"
}

def run_navigation():
    r = sr.Recognizer()
    with sr.Microphone() as src:
        speak_gtts("Say directions from start place to end place")
        audio = r.listen(src)

    try:
        text = r.recognize_google(audio).lower()
    except:
        speak_gtts("I could not understand")
        return

    if "from" not in text or "to" not in text:
        speak_gtts("Say from place to place")
        return

    start = text.split("from")[1].split("to")[0].strip()
    end = text.split("to")[1].strip()

    payload = {
        "origin": {"address": start},
        "destination": {"address": end},
        "travelMode": "DRIVE",
        "languageCode": "en-US"
    }

    res = requests.post(ROUTE_API, headers=HEADERS, json=payload).json()

    if "routes" not in res:
        speak_gtts("Unable to fetch directions")
        return

    steps = res["routes"][0]["legs"][0]["steps"]

    speak_gtts(f"Starting navigation from {start} to {end}")
    for s in steps:
        speak_gtts(s["navigationInstruction"]["instructions"])
    speak_gtts("Destination reached")

def inference_task(frame, mode):
    """
    Runs the heavy inference in a separate thread.
    Returns: (mode, visual_data, text_data)
    """
    if mode == "yolo":
        results = yolo(frame, conf=0.5, imgsz=256, max_det=5, verbose=False)
        r = results[0]
        
        objs = set()
        if r.boxes:
            for c in r.boxes.cls:
                objs.add(yolo.names[int(c)])
        sentence = ", ".join(sorted(objs))
        
        return ("yolo", r.boxes, sentence)

    elif mode == "ocr":
        gray = cv2.cvtColor(frame, cv2.COLOR_RGB2GRAY)
        text = pytesseract.image_to_string(gray).strip()
        return ("ocr", None, text)

    elif mode == "face":
        gray = cv2.cvtColor(frame, cv2.COLOR_RGB2GRAY)
        faces = face_cascade.detectMultiScale(gray, 1.3, 5)
        
        face_data = []
        recognized_name = ""
        
        for (x, y, w, h) in faces:
            face_roi = cv2.resize(gray[y:y+h, x:x+w], (200, 200))
            label, conf = face_model.predict(face_roi)
            name = label_map[label] if conf < 70 else "Unknown"
            
            face_data.append((x, y, w, h, name))
            if name != "Unknown":
                recognized_name = name
                
        return ("face", face_data, recognized_name)

    return (mode, None, None)

def main():
    gpio_setup()

    threading.Thread(target=start_command_server, daemon=True).start()
    threading.Thread(target=start_video_server, daemon=True).start()
    threading.Thread(target=start_audio_server, daemon=True).start()
    threading.Thread(target=gps_thread, daemon=True).start()

    q = Queue(maxsize=QUEUE_MAX)
    cam = CameraThread(q)
    cam.start()

    executor = concurrent.futures.ThreadPoolExecutor(max_workers=1)
    future = None

    last_spoken_yolo = ""
    last_spoken_face = ""
    last_ocr_time = 0
    OCR_SPEAK_INTERVAL = 3

    current_overlay_mode = "yolo"
    current_overlay_data = None 

    print("System Started with Threaded Inference.")
    print("Command Port: 5000")
    print("Video Port:   5001")
    print("Audio Port:   5002")

    while True:
        try:
            frame = q.get(timeout=1)
        except Empty:
            continue

        with mode_lock:
            current_mode = mode

        display_frame = frame.copy()

        if future is not None and future.done():
            processed_mode, vis_data, text_data = future.result()
            future = None
            
            current_overlay_mode = processed_mode
            current_overlay_data = vis_data

            if processed_mode == "yolo":
                if text_data and text_data != last_spoken_yolo:
                    last_spoken_yolo = text_data
                    speak_espeak(text_data)
            
            elif processed_mode == "ocr":
                now = time.time()
                if text_data and len(text_data) > 3 and (now - last_ocr_time > OCR_SPEAK_INTERVAL):
                    last_ocr_time = now
                    speak_gtts(text_data)

            elif processed_mode == "face":
                if text_data and text_data != last_spoken_face:
                    last_spoken_face = text_data
                    print(f"Face Detected: {text_data}")
                    speak_espeak(text_data)

        if future is None:
            if current_mode == "nav":
                
                set_mode("busy")
                run_navigation()
                set_mode("yolo")
                current_overlay_data = None
            elif current_mode != "busy":
                future = executor.submit(inference_task, frame.copy(), current_mode)

        if current_overlay_mode == "yolo" and current_overlay_data is not None:
            boxes = current_overlay_data
            for box in boxes:
                coords = box.xyxy[0].cpu().numpy().astype(int)
                x1, y1, x2, y2 = coords
                c = int(box.cls[0])
                conf = float(box.conf[0])
                name = yolo.names[c]
                
                label = f"{name} {conf:.2f}"
                cv2.rectangle(display_frame, (x1, y1), (x2, y2), (0, 255, 0), 2)
                cv2.putText(display_frame, label, (x1, y1 - 10), 
                           cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 2)
                           
        elif current_overlay_mode == "face" and current_overlay_data is not None:
            for (x, y, w, h, name) in current_overlay_data:
                color = (0, 255, 0) if name != "Unknown" else (0, 0, 255)
                cv2.rectangle(display_frame, (x, y), (x+w, y+h), color, 2)
                if name:
                    cv2.putText(display_frame, name, (x, y - 10),
                               cv2.FONT_HERSHEY_SIMPLEX, 0.8, color, 2)
                               
        elif current_overlay_mode == "ocr":
                cv2.putText(display_frame, "OCR MODE", (30, 30), 
                           cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 0, 255), 2)

        cv2.imshow("Pi Vision System", display_frame)
        if cv2.waitKey(1) & 0xFF == ord("q"):
            break

    stop_event.set()
    GPIO.cleanup()
    cv2.destroyAllWindows()
    if future:
         future.cancel()
    executor.shutdown(wait=False)

if __name__ == "__main__":
    main()

```

# Firebase Code

## firebase_service.dart

```dart
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/user_model.dart';

class FirebaseService {
  static FirebaseAuth get firebaseAuth => _auth;
    static Future<void> updateProfileImage(String userId, String url) async {
      await _firestore.collection('users').doc(userId).update({'profileImageUrl': url});
    }
  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Future<UserModel?> signUp({
    required String email,
    required String password,
    required String name,
    required String role,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      final userModel = UserModel(
        userId: credential.user!.uid,
        email: email,
        name: name,
        role: role,
        linkedDeviceId: null,
        createdAt: DateTime.now(),
      );
      
      await _firestore.collection('users').doc(credential.user!.uid).set({
        'userId': userModel.userId,
        'email': userModel.email,
        'name': userModel.name,
        'role': userModel.role,
        'linkedDeviceId': userModel.linkedDeviceId,
        'createdAt': userModel.createdAt,
      });
      
      return userModel;
    } on FirebaseAuthException catch (e) {
      print('SignUp Error: ${e.message}');
      rethrow;
    }
  }

  static Future<UserModel?> login({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      final doc = await _firestore
          .collection('users')
          .doc(credential.user!.uid)
          .get();
      
      if (doc.exists) {
        return UserModel.fromJson(doc.data() as Map<String, dynamic>);
      }
      return null;
    } on FirebaseAuthException catch (e) {
      print('Login Error: ${e.message}');
      rethrow;
    }
  }

  static Future<UserModel?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;
    
    final doc = await _firestore.collection('users').doc(user.uid).get();
    if (doc.exists) {
      return UserModel.fromJson(doc.data() as Map<String, dynamic>);
    }
    return null;
  }

  static Future<void> logout() async {
    await _auth.signOut();
  }

  static Future<void> saveLocationUpdate({
    required String userId,
    required double latitude,
    required double longitude,
  }) async {
    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('locations')
          .add({
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': DateTime.now(),
      });
    } catch (e) {
      print('Location Save Error: $e');
    }
  }

  static Stream<QuerySnapshot> getLocationHistory(String userId) {
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('locations')
        .orderBy('timestamp', descending: true)
        .limit(288)
        .snapshots();
  }

  static Future<void> sendEmergencyAlert({
    required String userId,
    required String alertType,
    required double latitude,
    required double longitude,
  }) async {
    try {
      await _firestore.collection('alerts').add({
        'userId': userId,
        'type': alertType,
        'latitude': latitude,
        'longitude': longitude,
        'timestamp': DateTime.now(),
        'severity': 'high',
        'read': false,
      });
    } catch (e) {
      print('Alert Send Error: $e');
    }
  }
}
```

## notification_service.dart

```dart
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static Future<void> initialize() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );

    print('Notification permissions: ${settings.authorizationStatus}');

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    
    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings();

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(initSettings);

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      _handleForegroundMessage(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _handleMessageTap(message);
    });
  }

  static Future<String?> getDeviceToken() async {
    return await _messaging.getToken();
  }

  static void _handleForegroundMessage(RemoteMessage message) {
    print('Foreground message: ${message.notification?.title}');

    _localNotifications.show(
      message.hashCode,
      message.notification?.title ?? 'Alert',
      message.notification?.body ?? 'New alert received',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'emergency_alerts',
          'Emergency Alerts',
          channelDescription: 'Alerts for emergencies',
          importance: Importance.max,
          priority: Priority.high,
          sound: RawResourceAndroidNotificationSound('siren'),
        ),
        iOS: DarwinNotificationDetails(
          sound: 'siren.aiff',
        ),
      ),
    );
  }

  static void _handleMessageTap(RemoteMessage message) {
    print('Message tapped: ${message.data}');
  }

  static Future<void> showEmergencyAlert({
    required String title,
    required String body,
    required String alertType,
  }) async {
    await _localNotifications.show(
      DateTime.now().millisecond,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'emergency_alerts',
          'Emergency Alerts',
          channelDescription: 'Critical alerts',
          importance: Importance.max,
          priority: Priority.high,
          enableVibration: true,
          playSound: true,
          sound: RawResourceAndroidNotificationSound('siren'),
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          sound: 'siren.aiff',
        ),
      ),
    );
  }
}
```

## messaging_service.dart

```dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'tts_service.dart';

class MessagingService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> sendMessage({required String fromUserId, required String toDeviceId, required String message}) async {
    final payload = {
      'from': fromUserId,
      'toDevice': toDeviceId,
      'message': message,
      'createdAt': FieldValue.serverTimestamp(),
      'read': false,
    };
    try {
      await _db.collection('messages').add(payload);
      if (kDebugMode) print('Message sent: $payload');
    } catch (e) {
      if (kDebugMode) print('Send message error: $e');
      rethrow;
    }
  }

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>> listenForMessages(String deviceId, {bool autoSpeak = true}) {
    final sub = _db
        .collection('messages')
        .where('toDevice', isEqualTo: deviceId)
        .where('read', isEqualTo: false)
        .snapshots()
        .listen((snap) async {
      for (final doc in snap.docs) {
        final data = doc.data();
        final text = data['message'] ?? '';
        if (autoSpeak) {
          await TtsService().speak(text);
        }
        try {
          await doc.reference.update({'read': true});
        } catch (e) {
          if (kDebugMode) print('Mark read error: $e');
        }
      }
    });
    return sub;
  }
}

```

## alert_service.dart

```dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

class AlertService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Future<void> sendSos({required String deviceId, required String message, Map<String, dynamic>? extra}) async {
    final payload = {
      'deviceId': deviceId,
      'message': message,
      'type': 'SOS',
      'createdAt': FieldValue.serverTimestamp(),
      'extra': extra ?? {},
    };
    try {
      await _db.collection('alerts').add(payload);
      if (kDebugMode) print('SOS sent: $payload');
      final String messageBody = () {
        var m = message;
        if (extra != null) {
          if (extra.containsKey('lat') && extra.containsKey('lng')) {
            m += '\nLocation: ${extra['lat']}, ${extra['lng']}';
          }
          if (extra.containsKey('phone')) {
            m += '\nContact: ${extra['phone']}';
          }
        }
        return m;
      }();

      Future<void> openSms(String phone, String body) async {
        final uri = Uri.parse('sms:$phone?body=${Uri.encodeComponent(body)}');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri);
        } else {
          if (kDebugMode) print('Cannot launch SMS for $phone');
        }
      }

      final List<String> phones = [];
      if (extra != null && extra['phone'] is String && (extra['phone'] as String).isNotEmpty) {
        phones.add(extra['phone'] as String);
      }
      try {
        final q = await _db
            .collection('users')
            .where('linkedDeviceId', isEqualTo: deviceId)
            .where('role', isEqualTo: 'guardian')
            .get();
        for (final doc in q.docs) {
          final data = doc.data();
          final phone = data['phone'];
          if (phone is String && phone.isNotEmpty && !phones.contains(phone)) phones.add(phone);
        }
      } catch (e) {
        if (kDebugMode) print('Error looking up guardian phones: $e');
      }

      for (final p in phones) {
        try {
          await openSms(p, messageBody);
        } catch (e) {
          if (kDebugMode) print('Error launching SMS for $p: $e');
        }
      }
    } catch (e) {
      if (kDebugMode) print('Error sending SOS: $e');
      rethrow;
    }
  }
}

```

# App Screens Code

## analytics_screen.dart

```dart
import 'package:flutter/material.dart';

class AnalyticsScreen extends StatelessWidget {
  const AnalyticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics'),
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.analytics_outlined,
              size: 80,
              color: theme.colorScheme.primary.withOpacity(0.5),
            ),
            const SizedBox(height: 16),
            Text(
              "Analytics Coming Soon",
              style: theme.textTheme.headlineSmall?.copyWith(
                color: theme.colorScheme.onBackground,
                fontWeight: FontWeight.bold
              ),
            ),
            const SizedBox(height: 8),
            Text(
              "We are working on bringing you data insights.",
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onBackground.withOpacity(0.6)
              ),
            ),
          ],
        ),
      ),
    );
  }
}

```

## camera_screen.dart

```dart
import 'package:flutter/material.dart';
import 'dart:typed_data';
import '../services/video_service.dart';
import '../services/audio_service.dart';
import 'package:provider/provider.dart';
import '../providers/tcp_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:gal/gal.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  final VideoService _videoService = VideoService();
  final AudioService _audioService = AudioService();
  bool _isConnected = false;
  bool _isTalking = false;
  Uint8List? _lastFrame;
  
  final TextEditingController _ipController = TextEditingController(text: '192.168.1.100');

  @override
  void initState() {
    super.initState();
    _audioService.initialize();
  }

  Future<void> _connect() async {
    try {
      final ip = _ipController.text;
      await _videoService.connect(ip, 5001);
      try {
        await _audioService.connect(ip, 5002);
      } catch (e) {
        print("Audio connect warning: $e");
      }
      setState(() {
        _isConnected = true;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Video Connection Failed: $e')),
      );
    }
  }

  void _disconnect() {
    _videoService.disconnect();
    _audioService.disconnect();
    setState(() {
      _isConnected = false;
    });
  }

  Future<void> _takeScreenshot() async {
    if (_lastFrame == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No video feed to capture!')),
      );
      return;
    }

    try {
      await Gal.putImageBytes(_lastFrame!);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Screenshot saved to Gallery!')),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving: $e')),
      );
    }
  }

  @override
  void dispose() {
    _videoService.dispose();
    _audioService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text("Live Pi Camera"),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: Colors.black45,
              borderRadius: BorderRadius.circular(12),
            ),
            child: IconButton(
              icon: const Icon(Icons.camera_alt, color: Colors.white),
              tooltip: "Take Screenshot",
              onPressed: _isConnected ? _takeScreenshot : null,
            ),
          ),
        ],
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      body: Stack(
        children: [
          Container(
            color: Colors.black,
            child: Center(
              child: StreamBuilder<Uint8List>(
                stream: _videoService.frameStream,
                builder: (context, snapshot) {
                  if (!snapshot.hasData || !_isConnected) {
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.videocam_off_outlined, size: 64, color: Colors.white.withOpacity(0.5)),
                        const SizedBox(height: 16),
                        Text(
                          "Camera is offline",
                          style: TextStyle(color: Colors.white.withOpacity(0.5)),
                        ),
                      ],
                    );
                  }
                  
                  _lastFrame = snapshot.data;

                  return Image.memory(
                    snapshot.data!,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    height: double.infinity,
                  );
                },
              ),
            ),
          ),

          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                 Padding(
                  padding: const EdgeInsets.only(top: 60, left: 16, right: 16),
                  child: Card(
                    color: Colors.black.withOpacity(0.6),
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _ipController,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                labelText: 'Pi IP Address',
                                labelStyle: TextStyle(color: Colors.grey.shade400),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: _isConnected ? _disconnect : _connect,
                            icon: Icon(_isConnected ? Icons.stop : Icons.play_arrow),
                            label: Text(_isConnected ? "Stop" : "Stream"),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _isConnected ? Colors.red.shade400 : theme.colorScheme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            ),
                          )
                        ],
                      ),
                    ),
                  ),
                ),

                if (_isConnected)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 32.0),
                    child: Listener(
                      onPointerDown: (_) async {
                        var status = await Permission.microphone.request();
                        if (status.isGranted) {
                          setState(() => _isTalking = true);
                          await _audioService.startStreaming();
                        } else {
                           ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Microphone permission needed')),
                          );
                        }
                      },
                      onPointerUp: (_) async {
                         setState(() => _isTalking = false);
                         await _audioService.stopStreaming();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: _isTalking ? 100 : 80,
                        height: _isTalking ? 100 : 80,
                        decoration: BoxDecoration(
                          color: _isTalking ? Colors.redAccent : theme.colorScheme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: (_isTalking ? Colors.redAccent : theme.colorScheme.primary).withOpacity(0.5),
                              blurRadius: 20,
                              spreadRadius: 4,
                            )
                          ],
                          border: Border.all(color: Colors.white, width: 4),
                        ),
                        child: Icon(
                          _isTalking ? Icons.mic : Icons.mic_none,
                          color: Colors.white,
                          size: _isTalking ? 48 : 36,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

```

## device_status.dart

```dart
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DeviceStatusScreen extends StatelessWidget {
  final String deviceId;
  const DeviceStatusScreen({super.key, required this.deviceId});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Device Status'), elevation: 0, backgroundColor: Colors.transparent),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance.collection('devices').doc(deviceId).snapshots(),
        builder: (context, snap) {
           if (snap.hasError) return Center(child: Text('Error', style: TextStyle(color: theme.colorScheme.error)));
           if (!snap.hasData) return const Center(child: CircularProgressIndicator());
           final data = snap.data!.data() ?? {};
           final lastLoc = data['lastLocation'] ?? {};
           final isOnline = data['online'] == true;

           return Padding(
             padding: const EdgeInsets.all(16.0),
             child: Column(
               crossAxisAlignment: CrossAxisAlignment.stretch,
               children: [
                 Card(
                   child: Padding(
                     padding: const EdgeInsets.all(16.0),
                     child: Column(
                       crossAxisAlignment: CrossAxisAlignment.start,
                       children: [
                         Row(
                           children: [
                             CircleAvatar(
                               backgroundColor: theme.colorScheme.primaryContainer,
                               child: Icon(Icons.perm_device_information, color: theme.colorScheme.primary),
                             ),
                             const SizedBox(width: 16),
                             Column(
                               crossAxisAlignment: CrossAxisAlignment.start,
                               children: [
                                 Text('Device ID', style: theme.textTheme.bodySmall),
                                 Text(deviceId, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                               ],
                             ),
                           ],
                         ),
                       ],
                     ),
                   ),
                 ),
                 const SizedBox(height: 16),
                 Row(
                   children: [
                     Expanded(
                       child: _buildStatusCard(theme, Icons.battery_std, 'Battery', data['battery']?.toString() ?? 'Unknown'),
                     ),
                     const SizedBox(width: 16),
                     Expanded(
                       child: _buildStatusCard(
                         theme, 
                         Icons.wifi, 
                         'Status', 
                         isOnline ? 'Online' : 'Offline',
                         color: isOnline ? Colors.green : Colors.grey,
                       ),
                     ),
                   ],
                 ),
                 const SizedBox(height: 16),
                 Card(
                   child: Padding(
                     padding: const EdgeInsets.all(16),
                     child: Column(
                       crossAxisAlignment: CrossAxisAlignment.start,
                       children: [
                         Row(children: [Icon(Icons.location_on, color: theme.colorScheme.primary), const SizedBox(width: 8), const Text("Last Location")]),
                         const Divider(),
                         Text('Latitude: ${lastLoc['lat'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w500)),
                         Text('Longitude: ${lastLoc['lng'] ?? '-'}', style: const TextStyle(fontWeight: FontWeight.w500)),
                       ],
                     ),
                   ),
                 ),
               ],
             ),
           );
        },
      ),
    );
  }

  Widget _buildStatusCard(ThemeData theme, IconData icon, String title, String value, {Color? color}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(icon, size: 32, color: color ?? theme.colorScheme.primary),
            const SizedBox(height: 8),
            Text(title, style: theme.textTheme.bodySmall),
            Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}

```

## guardian_dashboard.dart

```dart
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import '../providers/location_provider.dart';
import '../providers/tcp_provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart' as app_auth;
import '../services/messaging_service.dart';

class GuardianDashboard extends StatefulWidget {
  const GuardianDashboard({super.key});

  @override
  State<GuardianDashboard> createState() => _GuardianDashboardState();
}

class _GuardianDashboardState extends State<GuardianDashboard> {
  GoogleMapController? _mapController;
  bool _showMap = true;

  @override
  @override
  Widget build(BuildContext context) {
    final locationProvider = Provider.of<LocationProvider>(context);
    final tcpProvider = Provider.of<TcpProvider>(context);
    final theme = Theme.of(context);

    final Set<Marker> markers = {};

    if (locationProvider.current != null) {
      markers.add(Marker(
        markerId: const MarkerId('me'),
        position: LatLng(locationProvider.current!.latitude, locationProvider.current!.longitude),
        infoWindow: const InfoWindow(title: 'You (Guardian)'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      ));
    }

    if (tcpProvider.deviceLocation != null) {
      markers.add(Marker(
        markerId: const MarkerId('pi'),
        position: tcpProvider.deviceLocation!,
        infoWindow: const InfoWindow(title: 'Pi Device'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
      ));
    }

    return Scaffold(
      extendBodyBehindAppBar: _showMap,
      appBar: AppBar(
        title: const Text('Guardian Dashboard'),
        backgroundColor: _showMap ? Colors.transparent : null,
        elevation: _showMap ? 0 : null, 
        actions: [
          IconButton(
            icon: Container(
              padding: const EdgeInsets.all(8),
              decoration: _showMap ? BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)) : null,
              child: Icon(_showMap ? Icons.list : Icons.map, color: _showMap ? Colors.white : theme.iconTheme.color),
            ),
            onPressed: () {
              setState(() {
                _showMap = !_showMap;
              });
            },
          )
        ],
        iconTheme: IconThemeData(color: _showMap ? Colors.white : theme.iconTheme.color),
        titleTextStyle: TextStyle(color: _showMap ? Colors.white : theme.textTheme.titleLarge?.color, fontSize: 20, fontWeight: FontWeight.bold),
      ),
      body: Column(
        children: [
          if (_showMap)
            Expanded(
              flex: 3,
              child: GoogleMap(
                initialCameraPosition: const CameraPosition(
                  target: LatLng(37.42796133580664, -122.085749655962),
                  zoom: 14,
                ),
                onMapCreated: (controller) => _mapController = controller,
                markers: markers,
                myLocationEnabled: true,
                myLocationButtonEnabled: false,
                padding: const EdgeInsets.only(top: 80, bottom: 20),
              ),
            ),

          Expanded(
            flex: 2,
            child: Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.background,
                borderRadius: _showMap ? const BorderRadius.vertical(top: Radius.circular(24)) : null,
                boxShadow: _showMap ? [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10, offset: const Offset(0, -5))] : null,
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                         Text("Recent Alerts", style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                         Chip(
                           label: Text("${markers.length} Active"),
                           backgroundColor: theme.colorScheme.primaryContainer,
                           labelStyle: TextStyle(color: theme.colorScheme.onPrimaryContainer),
                         ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: FirebaseFirestore.instance.collection('alerts').orderBy('createdAt', descending: true).limit(50).snapshots(),
                      builder: (context, snapshot) {
                        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                        final docs = snapshot.data!.docs;
                        if (docs.isEmpty) return Center(child: Text("No alerts yet", style: theme.textTheme.bodyLarge));
                        return ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          separatorBuilder: (c, i) => const SizedBox(height: 8),
                          itemCount: docs.length,
                          itemBuilder: (context, i) {
                            final d = docs[i];
                            final type = d['type'] ?? '';
                            final isDanger = type.toString().toLowerCase().contains('danger') || type.toString().toLowerCase().contains('fall');
                            
                            return Card(
                              elevation: 0,
                              color: isDanger ? Colors.red.withOpacity(0.1) : theme.colorScheme.surfaceVariant.withOpacity(0.3),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: isDanger ? Colors.red.withOpacity(0.3) : Colors.transparent),
                              ),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: isDanger ? Colors.red.withOpacity(0.2) : theme.colorScheme.primaryContainer,
                                  child: Icon(
                                    isDanger ? Icons.warning_amber_rounded : Icons.notifications_none,
                                    color: isDanger ? Colors.red : theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                                title: Text(d['message'] ?? 'Alert', style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(d['deviceId'] ?? 'Unknown Device'),
                                trailing: Text(
                                  type, 
                                  style: TextStyle(
                                    color: isDanger ? Colors.red : theme.colorScheme.primary,
                                    fontWeight: FontWeight.bold
                                  )
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.send_rounded),
        label: const Text('Message Device'),
        onPressed: () async {
            final controller = TextEditingController();
            final message = await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Send message'),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: controller, 
                      decoration: InputDecoration(
                        labelText: 'Message',
                        filled: true,
                        fillColor: theme.colorScheme.surfaceVariant.withOpacity(0.5),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Send')),
                ],
              ),
            );

            if (message != null && message.trim().isNotEmpty) {
              if (!context.mounted) return;
              final guardianId = context.read<app_auth.AuthProvider>().currentUser?.userId ?? 'guardian-unknown';
              final targetDevice = context.read<app_auth.AuthProvider>().currentUser?.linkedDeviceId ?? 'device-unknown';
              
              await MessagingService().sendMessage(fromUserId: guardianId, toDeviceId: targetDevice, message: message);
              
              if (tcpProvider.isConnected) {
                tcpProvider.sendMessage("MSG:$message");
              }
            }
        },
      ),
    );
  }
}

```

## home_screen.dart

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/location_provider.dart';
import 'location_map.dart';
import 'profile_screen.dart';

import 'analytics_screen.dart';
import 'camera_screen.dart';
import 'notifications_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;

  static const List<Widget> _screens = [
    LocationMap(),
    CameraScreen(),
    AnalyticsScreen(),
    ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      context.read<LocationProvider>().startTracking();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Guide'),
        elevation: 0,
        scrolledUnderElevation: 2,
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_outlined),
            tooltip: 'Notifications',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const NotificationsScreen(),
                ),
              );
            },
          ),
          PopupMenuButton(
            icon: const Icon(Icons.more_vert),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            itemBuilder: (context) => [
              PopupMenuItem(
                child: const Row(children: [Icon(Icons.camera_alt, size: 20), SizedBox(width: 8), Text('Camera')]),
                onTap: () => Navigator.pushNamed(context, '/camera'),
              ),
              PopupMenuItem(
                child: const Row(children: [Icon(Icons.settings, size: 20), SizedBox(width: 8), Text('Settings')]),
                onTap: () => Navigator.pushNamed(context, '/settings'),
              ),
              PopupMenuItem(
                child: const Row(children: [Icon(Icons.logout, size: 20, color: Colors.red), SizedBox(width: 8), Text('Logout', style: TextStyle(color: Colors.red))]),
                onTap: () {
                  context.read<AuthProvider>().logout();
                  Navigator.pushReplacementNamed(context, '/login');
                },
              ),
            ],
          ),
        ],
      ),
      body: _screens[_selectedIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (index) => setState(() => _selectedIndex = index),
          backgroundColor: theme.colorScheme.surface,
          elevation: 0,
          indicatorColor: theme.colorScheme.primaryContainer,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.map_outlined),
              selectedIcon: Icon(Icons.map),
              label: 'Map',
            ),
            NavigationDestination(
              icon: Icon(Icons.camera_alt_outlined),
              selectedIcon: Icon(Icons.camera_alt),
              label: 'Camera',
            ),
            NavigationDestination(
              icon: Icon(Icons.analytics_outlined),
              selectedIcon: Icon(Icons.analytics),
              label: 'Analytics',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }

}
```

## location_map.dart

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import '../services/tcp_service.dart';
import '../services/pi_api_service.dart';

class LocationMap extends StatefulWidget {
  const LocationMap({super.key});

  @override
  State<LocationMap> createState() => _LocationMapState();
}

class _LocationMapState extends State<LocationMap> {
  GoogleMapController? _mapController;
  final TcpService _tcpService = TcpService();
  
  CameraPosition _cameraPosition = const CameraPosition(
    target: LatLng(37.4219999, -122.0840575),
    zoom: 14,
  );
  
  Marker? _piMarker;
  bool _loading = true;
  String? _error;
  
  String get _piIp {
    final uri = Uri.parse(PiApiService.baseUrl);
    return uri.host;
  }

  @override
  void initState() {
    super.initState();
    _requestLocationPermission();
    _connectAndListen();
  }

  Future<void> _requestLocationPermission() async {
    await Permission.location.request();
    try {
      Position position = await Geolocator.getCurrentPosition();
      setState(() {
        _cameraPosition = CameraPosition(
          target: LatLng(position.latitude, position.longitude),
          zoom: 15,
        );
      });
      _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(_cameraPosition),
      );
    } catch (e) {
      print("Could not get user location: $e");
    }
  }

  Future<void> _connectAndListen() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      print("Connecting to Pi at $_piIp:5000");
      await _tcpService.connect(_piIp, 5000);
      
      _tcpService.messageStream.listen((message) {
        if (message.startsWith("LOCATION:")) {
          _updatePiLocation(message);
        }
      });
      
      setState(() {
        _loading = false;
      });

    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Connection failed: $e';
          _loading = false;
        });
      }
    }
  }

  void _updatePiLocation(String message) {
    try {
      final parts = message.split(':')[1].split(',');
      final lat = double.parse(parts[0]);
      final lng = double.parse(parts[1]);
      
      final piPos = LatLng(lat, lng);

      setState(() {
        _piMarker = Marker(
          markerId: const MarkerId('pi'),
          position: piPos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: const InfoWindow(title: 'Raspberry Pi'),
        );
      });

    } catch (e) {
      print("Error parsing location: $e");
    }
  }

  @override
  void dispose() {
    _tcpService.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        GoogleMap(
          initialCameraPosition: _cameraPosition,
          myLocationEnabled: true,
          myLocationButtonEnabled: true,
          markers: _piMarker != null ? {_piMarker!} : {},
          onMapCreated: (controller) => _mapController = controller,
        ),
        if (_loading)
          const Positioned(
            top: 20,
            left: 0,
            right: 0,
            child: Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(8.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(strokeWidth: 2),
                      SizedBox(width: 8),
                      Text("Connecting to Pi..."),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_error != null)
          Positioned(
            top: 20,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  "$_error\nEnsure Pi is running pi_main.py and GPS is active.",
                  style: const TextStyle(color: Colors.white),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

```

## login_screen.dart

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isSignUp = false;
  final _nameController = TextEditingController();
  String? _selectedRole;
  final List<String> _roles = [
    'father', 'mother', 'brother', 'sister', 'wife', 'husband', 'relative'
  ];

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _handleAuth() {
    final authProvider = context.read<AuthProvider>();

    if (_isSignUp) {
      if (_selectedRole == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select a role.')),
        );
        return;
      }
      authProvider.signup(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        name: _nameController.text.trim(),
        role: _selectedRole,
      ).then((success) {
        if (success && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Sign up successful!')),
          );
          Navigator.of(context).pushReplacementNamed('/home');
        }
      });
    } else {
      authProvider.login(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      ).then((success) {
        if (success && mounted) {
          Navigator.of(context).pushReplacementNamed('/home');
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [const Color(0xFF0F172A), const Color(0xFF1E3A8A)]
                : [const Color(0xFFEFF6FF), const Color(0xFFDBEAFE)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      Icons.visibility,
                      size: 80,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Smart Guide',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onBackground,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isSignUp ? 'Create your account' : 'Welcome back',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onBackground.withOpacity(0.7),
                      ),
                    ),
                    const SizedBox(height: 32),

                    Card(
                      elevation: 8,
                      shadowColor: Colors.black12,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_isSignUp) ...[
                              TextFormField(
                                controller: _nameController,
                                decoration: const InputDecoration(
                                  labelText: 'Full Name',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                value: _selectedRole,
                                items: _roles.map((role) {
                                  return DropdownMenuItem(
                                    value: role,
                                    child: Text(role[0].toUpperCase() + role.substring(1)),
                                  );
                                }).toList(),
                                onChanged: (val) => setState(() => _selectedRole = val),
                                decoration: const InputDecoration(
                                  labelText: 'Select Role',
                                  prefixIcon: Icon(Icons.group_outlined),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],

                            TextFormField(
                              controller: _emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            ),
                            const SizedBox(height: 16),

                            TextFormField(
                              controller: _passwordController,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'Password',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                            ),

                            const SizedBox(height: 24),

                            if (context.watch<AuthProvider>().error != null)
                              Container(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.red.shade200),
                                ),
                                child: Row(
                                  children: [
                                    Icon(Icons.error_outline, color: Colors.red.shade700, size: 20),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        context.read<AuthProvider>().error!,
                                        style: TextStyle(color: Colors.red.shade900, fontSize: 13),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            Consumer<AuthProvider>(
                              builder: (context, auth, _) {
                                return ElevatedButton(
                                  onPressed: auth.isLoading ? null : _handleAuth,
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(vertical: 16),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  child: auth.isLoading
                                      ? const SizedBox(
                                          height: 24,
                                          width: 24,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : Text(
                                          _isSignUp ? 'Sign Up' : 'Log In',
                                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                        ),
                                );
                              },
                            ),

                            const SizedBox(height: 24),

                            TextButton(
                              onPressed: () => setState(() => _isSignUp = !_isSignUp),
                              child: RichText(
                                textAlign: TextAlign.center,
                                text: TextSpan(
                                  style: theme.textTheme.bodyMedium,
                                  children: [
                                    TextSpan(
                                      text: _isSignUp ? 'Already have an account? ' : 'Don\'t have an account? ',
                                      style: TextStyle(color: theme.textTheme.bodySmall?.color),
                                    ),
                                    TextSpan(
                                      text: _isSignUp ? 'Log In' : 'Sign Up',
                                      style: TextStyle(
                                        color: theme.colorScheme.primary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

```

## notifications_screen.dart

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/alert_provider.dart';
import '../models/alert_model.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  IconData _iconForType(String type) {
    switch (type) {
      case 'sos_pressed':
        return Icons.warning_amber_rounded;
      case 'fall':
        return Icons.health_and_safety_rounded;
      case 'geofence_exit':
        return Icons.location_off_rounded;
      case 'battery_low':
        return Icons.battery_alert_rounded;
      default:
        return Icons.notifications;
    }
  }

  Color _colorForSeverity(String severity) {
    switch (severity) {
      case 'high':
        return Colors.red;
      case 'medium':
        return Colors.orange;
      default:
        return Colors.blue;
    }
  }

  String _titleForType(String type) {
    switch (type) {
      case 'sos_pressed':
        return 'SOS Button Pressed';
      case 'fall':
        return 'Fall Detected';
      case 'geofence_exit':
        return 'Geofence Exited';
      case 'battery_low':
        return 'Battery Low';
      default:
        return 'Notification';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<AlertProvider>().alerts;
    if (alerts.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: const Center(child: Text('No notifications')),
      );
    }

    final Map<String, List<AlertModel>> grouped = {};
    for (final alert in alerts) {
      final date = _formatDate(alert.timestamp);
      grouped.putIfAbsent(date, () => []).add(alert);
    }

    final sortedDates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: ListView.builder(
        itemCount: sortedDates.length,
        itemBuilder: (context, dateIdx) {
          final date = sortedDates[dateIdx];
          final dayAlerts = grouped[date]!;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  date,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.blueGrey),
                ),
              ),
              ...dayAlerts.map((alert) => Card(
                    color: alert.read ? Colors.white : Colors.blue[50],
                    elevation: alert.severity == 'high' ? 4 : 1,
                    margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: _colorForSeverity(alert.severity).withOpacity(0.15),
                        child: Icon(_iconForType(alert.type), color: _colorForSeverity(alert.severity)),
                      ),
                      title: Text(_titleForType(alert.type),
                          style: TextStyle(
                            fontWeight: alert.severity == 'high' ? FontWeight.bold : FontWeight.w600,
                            color: _colorForSeverity(alert.severity),
                          )),
                      subtitle: Text(
                        '${alert.timestamp.hour.toString().padLeft(2, '0')}:${alert.timestamp.minute.toString().padLeft(2, '0')} - Severity: ${alert.severity[0].toUpperCase()}${alert.severity.substring(1)}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      trailing: alert.read
                          ? null
                          : const Icon(Icons.fiber_new, color: Colors.green),
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}

```

## profile_screen.dart

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../providers/auth_provider.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  _ProfileScreenState createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _editing = false;
  bool _uploading = false;
  late TextEditingController _nameController;
  late TextEditingController _numberController;
  late TextEditingController _ageController;
  String? _selectedGender;
  String? _selectedRole;
  final List<String> _genders = ['Male', 'Female', 'Other'];
  final List<String> _roles = ['Guardian', 'Ward'];

  Widget _buildWelcomeMessage(user) {
    String role = user.role ?? '';
    String name = user.name ?? '';
    String displayRole =
        role.isNotEmpty ? role[0].toUpperCase() + role.substring(1) : '';
    String message = name.isNotEmpty
        ? 'Welcome, $name${displayRole.isNotEmpty ? ' ($displayRole)' : ''}!'
        : 'Welcome!';
    return Text(
      message,
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.blue[900],
            fontWeight: FontWeight.w600,
          ),
      textAlign: TextAlign.center,
    );
  }

  Widget _profileDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('$label:', style: const TextStyle(fontWeight: FontWeight.w600)),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w400),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _numberController = TextEditingController();
    _ageController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _numberController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage(String userId) async {
    setState(() => _uploading = true);
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      final ref =
          FirebaseStorage.instance.ref().child('profile_images/$userId.jpg');
      await ref.putData(await pickedFile.readAsBytes());
      final url = await ref.getDownloadURL();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(userId)
          .update({'profileImageUrl': url});
    }
    setState(() => _uploading = false);
  }

  Future<void> _saveProfile(String userId) async {
    await FirebaseFirestore.instance.collection('users').doc(userId).update({
      'name': _nameController.text,
      'number': _numberController.text,
      'gender': _selectedGender,
      'age': int.tryParse(_ageController.text),
      'role': _selectedRole,
    });
    final updatedDoc =
        await FirebaseFirestore.instance.collection('users').doc(userId).get();
    if (updatedDoc.exists) {
      final updatedUser = updatedDoc.data();
      if (updatedUser != null) {
        final authProvider = context.read<AuthProvider>();
        final current = authProvider.currentUser;
        if (current != null) {
          authProvider.currentUser = current.copyWith(
            name: updatedUser['name'] ?? current.name,
            number: updatedUser['number'] ?? current.number,
            gender: updatedUser['gender'] ?? current.gender,
            age: updatedUser['age'] ?? current.age,
            role: updatedUser['role'] ?? current.role,
          );
        }
      }
    }
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: user == null
            ? null
            : [
                IconButton(
                  icon: Icon(_editing ? Icons.close : Icons.edit),
                  tooltip: _editing ? 'Cancel' : 'Edit Profile',
                  onPressed: () => setState(() => _editing = !_editing),
                  style: IconButton.styleFrom(
                    backgroundColor: theme.colorScheme.surface.withOpacity(0.2),
                    foregroundColor: theme.colorScheme.onSurface,
                  ),
                ),
              ],
      ),
      body: user == null
          ? const Center(child: Text('No user data found.'))
          : Container(
              width: double.infinity,
              height: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [theme.colorScheme.background, theme.colorScheme.surface]
                      : [theme.colorScheme.primaryContainer.withOpacity(0.3), theme.colorScheme.background],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 100, 24, 24),
                child: Column(
                  children: [
                    Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: theme.colorScheme.surface, width: 4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 20,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: CircleAvatar(
                            radius: 64,
                            backgroundColor: theme.colorScheme.surfaceVariant,
                            backgroundImage: user.profileImageUrl != null && user.profileImageUrl!.isNotEmpty
                                ? NetworkImage(user.profileImageUrl!)
                                : null,
                            child: user.profileImageUrl == null || user.profileImageUrl!.isEmpty
                                ? Text(
                                    user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
                                    style: theme.textTheme.displayMedium?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                        if (! _editing) ...[
                          Positioned(
                              bottom: 0,
                              right: 0,
                              child: InkWell(
                                onTap: _uploading ? null : () => _pickAndUploadImage(user.userId),
                                borderRadius: BorderRadius.circular(20),
                                child: CircleAvatar(
                                  radius: 20,
                                  backgroundColor: theme.colorScheme.primary,
                                  child: _uploading
                                      ? const Padding(
                                          padding: EdgeInsets.all(4.0),
                                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                        )
                                      : const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                                ),
                              ),
                            ),
                          ],
                      ],
                    ),
                    const SizedBox(height: 24),
                    Text(
                      user.name,
                      style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user.email,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.textTheme.bodySmall?.color),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    
                    if (_editing) ...[
                      Card(
                        child: Padding(
                           padding: const EdgeInsets.all(24),
                           child: Column(
                             children: [
                               TextField(
                                controller: _nameController,
                                decoration: const InputDecoration(labelText: 'Full Name', prefixIcon: Icon(Icons.person_outline)),
                               ),
                               const SizedBox(height: 16),
                               TextField(
                                controller: _numberController,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(labelText: 'Phone Number', prefixIcon: Icon(Icons.phone_outlined)),
                               ),
                               const SizedBox(height: 16),
                               DropdownButtonFormField<String>(
                                value: _selectedGender,
                                items: _genders.map((g) => DropdownMenuItem(value: g, child: Text(g))).toList(),
                                onChanged: (val) => setState(() => _selectedGender = val),
                                decoration: const InputDecoration(labelText: 'Gender', prefixIcon: Icon(Icons.wc)),
                               ),
                               const SizedBox(height: 16),
                               TextField(
                                controller: _ageController,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Age', prefixIcon: Icon(Icons.cake_outlined)),
                               ),
                               const SizedBox(height: 16),
                               DropdownButtonFormField<String>(
                                value: _selectedRole,
                                items: _roles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                                onChanged: (val) => setState(() => _selectedRole = val),
                                decoration: const InputDecoration(labelText: 'Role', prefixIcon: Icon(Icons.badge_outlined)),
                               ),
                               const SizedBox(height: 24),
                               ElevatedButton.icon(
                                icon: const Icon(Icons.save),
                                label: const Text('Save Changes'),
                                onPressed: () => _saveProfile(user.userId),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: theme.colorScheme.primary,
                                  foregroundColor: theme.colorScheme.onPrimary,
                                  minimumSize: const Size(double.infinity, 50),
                                ),
                               ),
                             ],
                           ),
                        ),
                      ),
                    ] else ...[
                       Card(
                         clipBehavior: Clip.antiAlias,
                         child: Column(
                           children: [
                             _buildDetailTile(context, Icons.phone_outlined, 'Phone', user.number ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.wc, 'Gender', user.gender ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.cake_outlined, 'Age', user.age?.toString() ?? 'Not set'),
                             _buildDivider(theme),
                             _buildDetailTile(context, Icons.badge_outlined, 'Role', user.role ?? 'Not set'),
                             _buildDivider(theme),
                             if (user.linkedDeviceId != null) ...[
                               _buildDetailTile(context, Icons.devices, 'Linked Device', user.linkedDeviceId!),
                               _buildDivider(theme),
                             ],
                             _buildDetailTile(context, Icons.calendar_today_outlined, 'Joined', user.createdAt != null ? _formatDate(user.createdAt!) : 'Unknown'),
                           ],
                         ),
                       ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildDetailTile(BuildContext context, IconData icon, String label, String value) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
    );
  }

  Widget _buildDivider(ThemeData theme) {
    return Divider(height: 1, thickness: 1, color: theme.colorScheme.surfaceVariant.withOpacity(0.5));
  }
}


```

## settings_screen.dart

```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/tcp_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _ipController = TextEditingController(text: '172.20.10.4');
  final TextEditingController _portController = TextEditingController(text: '5000');
  final TextEditingController _messageController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final tcpProvider = Provider.of<TcpProvider>(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings & Connectivity'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Raspberry Pi Connection',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _ipController,
              decoration: const InputDecoration(
                labelText: 'IP Address',
                border: OutlineInputBorder(),
                hintText: 'e.g., 192.168.1.100',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _portController,
              decoration: const InputDecoration(
                labelText: 'Port',
                border: OutlineInputBorder(),
                hintText: 'e.g., 5000',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: tcpProvider.isConnected
                        ? null
                        : () {
                            final host = _ipController.text;
                            final port = int.tryParse(_portController.text);
                            if (host.isNotEmpty && port != null) {
                              tcpProvider.connect(host, port);
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Connect'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: ElevatedButton(
                    onPressed: tcpProvider.isConnected
                        ? () => tcpProvider.disconnect()
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Disconnect'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Status: ${tcpProvider.status}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: tcpProvider.isConnected ? Colors.green : Colors.grey,
              ),
            ),
            const Divider(height: 40),
            const Text(
              'Communication Test',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    decoration: const InputDecoration(
                      labelText: 'Message',
                      hintText: 'Type a message...',
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: tcpProvider.isConnected
                      ? () {
                          if (_messageController.text.isNotEmpty) {
                            tcpProvider.sendMessage(_messageController.text);
                            _messageController.clear();
                          }
                        }
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              height: 200,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: Colors.grey),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ListView.builder(
                itemCount: tcpProvider.messages.length,
                itemBuilder: (context, index) {
                  return Text(tcpProvider.messages[index]);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

```

## splash_screen.dart

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart' as app_auth;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );

    _scaleAnim = CurvedAnimation(parent: _controller, curve: Curves.elasticOut);
    _fadeAnim = CurvedAnimation(parent: _controller, curve: const Interval(0.0, 0.8, curve: Curves.easeIn));

    _controller.forward();

    Future.delayed(const Duration(milliseconds: 2000), () async {
      if (!mounted) return;
      final auth = Provider.of<app_auth.AuthProvider>(context, listen: false);
      await auth.init();
      if (!mounted) return;
      if (auth.isLoggedIn) {
        Navigator.of(context).pushReplacementNamed('/home');
      } else {
        Navigator.of(context).pushReplacementNamed('/login');
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.colorScheme.primary,
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: ScaleTransition(
              scale: _scaleAnim,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 140,
                    height: 140,
                    child: Image.asset('assets/icons/app_icon.png', fit: BoxFit.contain),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Smart Guide',
                    style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.onPrimary, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

```

