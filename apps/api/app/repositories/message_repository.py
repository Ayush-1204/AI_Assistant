from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.models import Message


class MessageRepository:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def create(
        self,
        message: Message,
    ) -> Message:
        self.db.add(message)
        await self.db.commit()
        await self.db.refresh(message)
        return message

    async def get_by_id(
        self,
        message_id: int,
    ) -> Message | None:
        result = await self.db.execute(
            select(Message).where(
                Message.id == message_id
            )
        )

        return result.scalar_one_or_none()

    async def list_by_conversation(
        self,
        conversation_id: int,
    ) -> list[Message]:
        result = await self.db.execute(
            select(Message)
            .where(
                Message.conversation_id == conversation_id
            )
            .order_by(Message.created_at.asc())
        )

        return list(result.scalars().all())

    async def list_after(
        self,
        conversation_id: int,
        after_id: int | None = None,
    ) -> list[Message]:
        """Messages of a conversation newer than after_id (all of them when after_id is None), oldest first."""
        query = select(Message).where(Message.conversation_id == conversation_id)
        if after_id is not None:
            query = query.where(Message.id > after_id)
        result = await self.db.execute(query.order_by(Message.id.asc()))
        return list(result.scalars().all())

    async def update(
        self,
        message: Message,
    ) -> Message:
        await self.db.commit()
        await self.db.refresh(message)
        return message

    async def delete(
        self,
        message: Message,
    ) -> None:
        await self.db.delete(message)
        await self.db.commit()

    async def delete_many(
        self,
        messages: list[Message],
    ) -> None:
        for message in messages:
            await self.db.delete(message)
        await self.db.commit()