"""
WebSocket-сервер для E2E чата.
Сообщения НЕ сохраняются после доставки.
Сервер работает только как relay (ретранслятор).
"""

from fastapi import APIRouter, WebSocket, WebSocketDisconnect
from datetime import datetime
import json
import asyncio

router = APIRouter()


class ConnectionManager:
    """
    Управляет WebSocket-соединениями.
    
    ВАЖНО: Сообщения хранятся ТОЛЬКО в памяти на время передачи.
    После доставки — автоматически удаляются.
    Сервер никогда не сохраняет plaintext сообщения в базу данных.
    """

    def __init__(self):
        # user_id -> WebSocket
        self._connections: dict[str, WebSocket] = {}
        # Очередь недоставленных зашифрованных сообщений
        # Хранится ВРЕМЕННО — до подключения получателя (макс. 24 ч)
        self._pending: dict[str, list[dict]] = {}

    async def connect(self, user_id: str, websocket: WebSocket):
        await websocket.accept()
        self._connections[user_id] = websocket

        # Доставляем ожидающие сообщения
        if user_id in self._pending:
            for msg in self._pending[user_id]:
                await websocket.send_json(msg)
            # Удаляем после доставки!
            del self._pending[user_id]

    def disconnect(self, user_id: str):
        self._connections.pop(user_id, None)

    async def send_to_user(
        self,
        recipient_id: str,
        encrypted_payload: str,  # Зашифрованные данные — сервер не расшифровывает!
        sender_id: str,
        message_id: str,
        timestamp: str,
    ):
        message = {
            "type": "message",
            "id": message_id,
            "from": sender_id,
            "payload": encrypted_payload,  # Только зашифрованный blob
            "timestamp": timestamp,
        }

        if recipient_id in self._connections:
            # Пользователь онлайн — доставляем мгновенно
            await self._connections[recipient_id].send_json(message)
            # Не сохраняем после доставки ✅
        else:
            # Пользователь офлайн — временно ставим в очередь
            # (будет удалено после доставки)
            if recipient_id not in self._pending:
                self._pending[recipient_id] = []
            self._pending[recipient_id].append(message)

            # Авто-удаление через 24 часа если не доставлено
            asyncio.create_task(
                self._auto_delete_pending(recipient_id, message_id)
            )

    async def _auto_delete_pending(self, user_id: str, message_id: str):
        await asyncio.sleep(86400)  # 24 часа
        if user_id in self._pending:
            self._pending[user_id] = [
                m for m in self._pending[user_id] if m["id"] != message_id
            ]


manager = ConnectionManager()


@router.websocket("/ws/{user_id}")
async def websocket_endpoint(websocket: WebSocket, user_id: str):
    """
    WebSocket endpoint для E2E чата.
    
    Формат сообщения от клиента:
    {
        "to": "recipient_user_id",
        "id": "unique_message_id",
        "payload": "<base64-encrypted-ciphertext>"
    }
    
    Сервер никогда не видит plaintext!
    """
    await manager.connect(user_id, websocket)

    try:
        while True:
            raw = await websocket.receive_text()
            data = json.loads(raw)

            msg_type = data.get("type", "message")

            if msg_type == "message":
                recipient_id = data.get("to")
                encrypted_payload = data.get("payload")  # Зашифрованный blob
                message_id = data.get("id")

                if not all([recipient_id, encrypted_payload, message_id]):
                    await websocket.send_json({"type": "error", "detail": "Invalid message format"})
                    continue

                # Пересылаем получателю (НЕ сохраняем)
                await manager.send_to_user(
                    recipient_id=recipient_id,
                    encrypted_payload=encrypted_payload,
                    sender_id=user_id,
                    message_id=message_id,
                    timestamp=datetime.utcnow().isoformat(),
                )

                # Подтверждение отправителю
                await websocket.send_json({
                    "type": "ack",
                    "id": message_id,
                    "status": "delivered" if recipient_id in manager._connections else "pending",
                })

            elif msg_type == "typing":
                # Индикатор набора текста
                recipient_id = data.get("to")
                if recipient_id in manager._connections:
                    await manager._connections[recipient_id].send_json({
                        "type": "typing",
                        "from": user_id,
                        "is_typing": data.get("is_typing", False),
                    })

            elif msg_type == "ping":
                await websocket.send_json({"type": "pong"})

    except WebSocketDisconnect:
        manager.disconnect(user_id)
    except Exception as e:
        manager.disconnect(user_id)
