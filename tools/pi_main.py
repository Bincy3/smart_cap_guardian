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
import serial # Requires: pip install pyserial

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

# SET YOUR EMERGENCY NUMBER HERE
SOS_CONTACT_NUMBER = "+919526479706" # Replace with specific number

mode = "yolo"
mode_lock = threading.Lock()
stop_event = threading.Event()
audio_lock = threading.Lock()

# Global queues for TCP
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
            
            # Simple command handling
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
            
            # Encode frame to JPEG
            _, buffer = cv2.imencode('.jpg', frame, [cv2.IMWRITE_JPEG_QUALITY, 50])
            data = buffer.tobytes()
            
            # Send length (4 bytes) + data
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
    # Open aplay subprocess
    # -f S16_LE: Signed 16-bit Little Endian (standard for sound_stream)
    # -r 16000: Sample rate (default for sound_stream android/ios)
    # -c 1: Mono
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
                # flushing might cause stutters if too frequent, but ensures realtime
                # proc.stdin.flush() 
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
    
    # Locate decimal point
    dot_idx = val.find('.')
    if dot_idx == -1:
        return 0.0

    # Extract degrees: everything before the last 2 digits of the integer part
    # Example: 12345.67 -> Degrees: 123, Minutes: 45.67
    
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
    # Attempt to connect to serial port
    print("[GPS] Initializing Serial Connection...")
    ser = None
    try:
        # Common ports: /dev/ttyS0, /dev/serial0, /dev/ttyUSB0
        # Try finding one that exists
        port = '/dev/ttyS0'
        if os.path.exists('/dev/ttyUSB0'):
            port = '/dev/ttyUSB0'
        elif os.path.exists('/dev/serial0'):
            port = '/dev/serial0'
            
        ser = serial.Serial(port, baudrate=9600, timeout=1)
        print(f"[GPS] Connected to {port}")
    except Exception as e:
        print(f"[GPS] Error connecting to UART: {e}")
        return

    while not stop_event.is_set():
        try:
            line = ser.readline().decode('ascii', errors='replace').strip()
            if line.startswith('$GPGGA') or line.startswith('$GPRMC'):
                parts = line.split(',')
                
                # Check if we have a fix (for GGA, fix quality is index 6)
                # For RMC, status is index 2 ('A' = Active)
                
                lat_decimal = 0.0
                lng_decimal = 0.0
                valid = False

                if line.startswith('$GPGGA'):
                    # $GPGGA,123519,4807.038,N,01131.000,E,1,08,0.9,545.4,M,46.9,M,,*47
                    if len(parts) > 5 and parts[6] != '0': # Fix quality > 0
                        lat_raw = parts[2]
                        lat_dir = parts[3]
                        lng_raw = parts[4]
                        lng_dir = parts[5]
                        
                        lat_decimal = parse_nmea_coord(lat_raw, lat_dir)
                        lng_decimal = parse_nmea_coord(lng_raw, lng_dir)
                        valid = True
                        
                elif line.startswith('$GPRMC'):
                    # $GPRMC,123519,A,4807.038,N,01131.000,E,022.4,084.4,230394,003.1,W*6A
                    if len(parts) > 6 and parts[2] == 'A': # Status 'A' = Valid
                        lat_raw = parts[3]
                        lat_dir = parts[4]
                        lng_raw = parts[5]
                        lng_dir = parts[6]
                        
                        lat_decimal = parse_nmea_coord(lat_raw, lat_dir)
                        lng_decimal = parse_nmea_coord(lng_raw, lng_dir)
                        valid = True

                if valid and lat_decimal != 0.0:
                    msg = f"LOCATION:{lat_decimal:.6f},{lng_decimal:.6f}"
                    broadcast_command(msg)
                    # Don't flood TCP, maybe wait a bit? 
                    # NMEA usually comes 1Hz, so blocking on readline is fine.
                    
        except Exception as e:
            print(f"[GPS] Read Error: {e}")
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
            
            # Update main Q
            if self.q.full():
                self.q.get_nowait()
            self.q.put_nowait(frame)

            # Update Video Stream Q (downscale for performance)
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
    # Send format: SOS:NUMBER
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
        # Run YOLO
        # verbose=False prevents flooding stdout
        results = yolo(frame, conf=0.5, imgsz=256, max_det=5, verbose=False)
        r = results[0]
        
        # Build sentence
        objs = set()
        if r.boxes:
            for c in r.boxes.cls:
                objs.add(yolo.names[int(c)])
        sentence = ", ".join(sorted(objs))
        
        # We return the Result object (contains boxes) to draw later
        # We clone the boxes to ensure thread safety if needed, 
        # but Ultralytics Results are generally just data containers.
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

    # Start TCP Threads
    threading.Thread(target=start_command_server, daemon=True).start()
    threading.Thread(target=start_video_server, daemon=True).start()
    threading.Thread(target=start_audio_server, daemon=True).start()
    threading.Thread(target=gps_thread, daemon=True).start()

    q = Queue(maxsize=QUEUE_MAX)
    cam = CameraThread(q)
    cam.start()

    # ThreadPool for Inference
    executor = concurrent.futures.ThreadPoolExecutor(max_workers=1)
    future = None

    # State variables
    last_spoken_yolo = ""
    last_spoken_face = ""
    last_ocr_time = 0
    OCR_SPEAK_INTERVAL = 3

    # For drawing
    current_overlay_mode = "yolo"
    current_overlay_data = None 

    print("System Started with Threaded Inference.")
    print("Command Port: 5000")
    print("Video Port:   5001")
    print("Audio Port:   5002")

    while True:
        try:
            # We want to pull the latest frame always
            frame = q.get(timeout=1)
        except Empty:
            continue

        with mode_lock:
            current_mode = mode

        # Display helper
        display_frame = frame.copy()

        # 1. HANDLE INFERENCE RESULT
        if future is not None and future.done():
            processed_mode, vis_data, text_data = future.result()
            future = None
            
            # Update what we draw
            current_overlay_mode = processed_mode
            current_overlay_data = vis_data

            # Logic for Speech
            if processed_mode == "yolo":
                if text_data and text_data != last_spoken_yolo:
                    last_spoken_yolo = text_data
                    speak_espeak(text_data)
            
            elif processed_mode == "ocr":
                now = time.time()
                # Text data is the OCR string
                if text_data and len(text_data) > 3 and (now - last_ocr_time > OCR_SPEAK_INTERVAL):
                    last_ocr_time = now
                    speak_gtts(text_data)

            elif processed_mode == "face":
                if text_data and text_data != last_spoken_face:
                    last_spoken_face = text_data
                    print(f"Face Detected: {text_data}")
                    speak_espeak(text_data)

        # 2. SUBMIT NEW TASK (if idle)
        if future is None:
            if current_mode == "nav":
                # Nav is special, it's blocking in the original code but we should handle it carefully.
                # The original code blocked everything. 
                # For now, let's keep it blocking OR skip it in thread?
                # The original code: set "busy", run_nav(), set "yolo", continue.
                # If we run it in thread, we need to handle "busy" state.
                # For simplicity, let's run NAV in the main thread as before (triggered once)
                # UNLESS we want to fix nav hang too. But Nav waits for user input.
                
                # We'll just execute it blocking here to match behavior, 
                # but user asked to fix "visual hang". Nav hang is expected (waiting for voice).
                # The visual hang during YOLO is the main issue.
                set_mode("busy")
                run_navigation()
                set_mode("yolo")
                # Reset overlay
                current_overlay_data = None
            elif current_mode != "busy":
                future = executor.submit(inference_task, frame.copy(), current_mode)

        # 3. DRAW OVERLAYS (using last known data)
        if current_overlay_mode == "yolo" and current_overlay_data is not None:
            # current_overlay_data is 'boxes'
            boxes = current_overlay_data
            for box in boxes:
                # box.xyxy is tensor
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
            # current_overlay_data is list of (x,y,w,h,name)
            for (x, y, w, h, name) in current_overlay_data:
                color = (0, 255, 0) if name != "Unknown" else (0, 0, 255)
                cv2.rectangle(display_frame, (x, y), (x+w, y+h), color, 2)
                if name:
                    cv2.putText(display_frame, name, (x, y - 10),
                               cv2.FONT_HERSHEY_SIMPLEX, 0.8, color, 2)
                               
        elif current_overlay_mode == "ocr":
                # Maybe draw a 'Scanning...' indicator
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
