import socket
import threading

def handle_client(client_socket, address):
    print(f"[NEW CONNECTION] {address} connected.")
    try:
        while True:
            data = client_socket.recv(1024)
            if not data:
                break
            message = data.decode('utf-8')
            print(f"[{address}] {message}")
            
            # Echo back
            response = f"Echo: {message}"
            client_socket.send(response.encode('utf-8'))
    except ConnectionResetError:
        pass
    finally:
        client_socket.close()
        print(f"[DISCONNECTED] {address} disconnected.")

def start_server(host='0.0.0.0', port=5000):
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        server.bind((host, port))
    except OSError as e:
        print(f"Error binding to {host}:{port} - {e}")
        return

    server.listen()
    print(f"[LISTENING] Server is listening on {host}:{port}")
    
    # Print IP Address
    hostname = socket.gethostname()
    local_ip = socket.gethostbyname(hostname)
    print(f"Server IP (Localhost): {local_ip}")

    while True:
        client_sock, addr = server.accept()
        thread = threading.Thread(target=handle_client, args=(client_sock, addr))
        thread.start()
        print(f"[ACTIVE CONNECTIONS] {threading.active_count() - 1}")

if __name__ == "__main__":
    start_server()
