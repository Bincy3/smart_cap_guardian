import socket
import time
import threading

HOST = '0.0.0.0'
PORT = 5000

def start_mock_server():
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    
    try:
        server.bind((HOST, PORT))
        server.listen()
        print(f"[MOCK PI] Listening on {HOST}:{PORT}")
        
        # Print Local IPs
        hostname = socket.gethostname()
        try:
            local_ip = socket.gethostbyname(hostname)
            print(f"[MOCK PI] Your IP seems to be: {local_ip}")
            # Get actual local IP if connected to network (best effort)
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.connect(("8.8.8.8", 80))
            print(f"[MOCK PI] Network IP: {s.getsockname()[0]}")
            s.close()
        except:
            pass
            
        print(f"[MOCK PI] Make sure your phone/emulator is on the same network/wifi.")
        print(f"[MOCK PI] Connect your App to the IP shown above.")
    except Exception as e:
        print(f"Error starting server: {e}")
        return

    while True:
        try:
            client, addr = server.accept()
            print(f"[MOCK PI] App Connected: {addr}")
            
            # Interact with the client
            handle_client(client)
            
        except KeyboardInterrupt:
            break
        except Exception as e:
            print(f"Connection error: {e}")

def handle_client(client):
    try:
        print("\nOPTIONS:")
        print("1. Send SOS (Default Number)")
        print("2. Send SOS (Custom Number)")
        print("3. Send Location")
        print("4. Exit Client")
        
        while True:
            choice = input("\nEnter choice (1-4): ").strip()
            
            if choice == '1':
                # Default number from pi_main.py
                msg = "SOS:+919526479706"
                client.send(msg.encode('utf-8'))
                print(f"Sent: {msg}")
                
            elif choice == '2':
                num = input("Enter number (e.g. +1234567890): ").strip()
                msg = f"SOS:{num}"
                client.send(msg.encode('utf-8'))
                print(f"Sent: {msg}")
                
            elif choice == '3':
                # Random location
                msg = "LOCATION:37.421998,-122.084"
                client.send(msg.encode('utf-8'))
                print(f"Sent: {msg}")
                
            elif choice == '4':
                break
                
            time.sleep(0.5)
            
    except Exception as e:
        print(f"Client disconnected: {e}")
    finally:
        client.close()
        print("[MOCK PI] Client closed. Waiting for new connection...")

if __name__ == "__main__":
    start_mock_server()
