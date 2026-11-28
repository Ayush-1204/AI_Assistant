from fastapi import HTTPException, status

from app.db.models import Message
from app.repositories import (
    ConversationRepository,
    MessageRepository,
)
from app.schemas.message import MessageCreate, MessageUpdate
from app.services.widget_state import apply_checklist_state


class MessageService:
    def __init__(
        self,
        message_repository: MessageRepository,
        conversation_repository: ConversationRepository,
    ):
        self.message_repository = message_repository
        self.conversation_repository = conversation_repository

    async def create(
        self,
        conversation_id: int,
        data: MessageCreate,
    ) -> Message:
        conversation = await self.conversation_repository.get_by_id(
            conversation_id
        )

        if conversation is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found",
            )

        message = Message(
            conversation_id=conversation_id,
            role=data.role.value,
            content=data.content,
        )

        return await self.message_repository.create(message)

    async def get_by_id(
        self,
        message_id: int,
    ) -> Message:
        message = await self.message_repository.get_by_id(message_id)

        if message is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Message not found",
            )

        return message

    async def list_by_conversation(
        self,
        conversation_id: int,
    ) -> list[Message]:
        conversation = await self.conversation_repository.get_by_id(
            conversation_id
        )

        if conversation is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found",
            )

        return await self.message_repository.list_by_conversation(
            conversation_id
        )

    async def list_after(
        self,
        conversation_id: int,
        after_id: int | None = None,
    ) -> list[Message]:
        """Messages newer than after_id, oldest first. Callers must have validated the conversation."""
        return await self.message_repository.list_after(conversation_id, after_id)

    async def update(
        self,
        message_id: int,
        data: MessageUpdate,
    ) -> Message:
        message = await self.get_by_id(message_id)

        if data.content is not None:
            message.content = data.content

        return await self.message_repository.update(message)

    async def delete_last_n_messages(
        self,
        conversation_id: int,
        count: int = 2
    ) -> None:
        messages = await self.list_by_conversation(conversation_id)
        if len(messages) >= count:
            for message in messages[-count:]:
                await self.message_repository.delete(message)
    
    async def delete_messages_from_index(
        self,
        conversation_id: int,
        from_index: int
    ) -> None:
        messages = await self.list_by_conversation(conversation_id)
        if 0 <= from_index < len(messages):
            to_delete = messages[from_index:]
            await self.message_repository.delete_many(to_delete)
    
    async def update_widget_state(
        self,
        conversation_id: int,
        message_index: int,
        widget_id: str,
        checked: list[str],
    ) -> Message:
        messages = await self.list_by_conversation(conversation_id)
        if not 0 <= message_index < len(messages):
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Message not found")
        message = messages[message_index]
        updated = apply_checklist_state(message.content, widget_id, checked)
        if updated is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Checklist not found in that message")
        message.content = updated
        return await self.message_repository.update(message)

    async def get_history(
        self,
        conversation_id: int,
    ) -> list[dict]:
        """
        Return the conversation history formatted
        for the LLM provider.
        """

        messages = await self.list_by_conversation(
            conversation_id,
        )

        return [
            {
                "role": message.role,
                "content": message.content,
            }
            for message in messages
        ]

    async def delete(
        self,
        message_id: int,
    ) -> None:
        message = await self.get_by_id(message_id)

        await self.message_repository.delete(message)