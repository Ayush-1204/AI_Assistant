from fastapi import APIRouter, Depends, Query

from app.dependencies import (
    get_current_user,
    get_retrieval_service,
)
from app.schemas.debug import (
    RetrievalDebugResponse,
    RetrievalDebugResult,
)
from app.services.retrieval.retrieval_service import RetrievalService


def _document_title(document) -> str:
    return (
        getattr(document, "title", None)
        or getattr(document, "original_filename", None)
        or getattr(document, "filename", None)
        or "Untitled Document"
    )

router = APIRouter(
    prefix="/debug",
    tags=["Debug"],
)


@router.post("/search")
async def debug_search(

    query: str,

    current_user=Depends(
        get_current_user,
    ),

    retrieval: RetrievalService = Depends(
        get_retrieval_service,
    ),

):

    chunks = await retrieval.retrieve(
        query=query,
        user_id=current_user.id,
    )

    return {
        "query": query,
        "embedding_dimension": 768,
        "threshold": retrieval.default_similarity_threshold,
        "retrieved": len(chunks),
        "results": [
            {
                "document_title": _document_title(c.chunk.document),
                "chunk_id": c.chunk.id,
                "chunk_index": c.chunk.chunk_index,
                "token_count": c.chunk.token_count,
                "distance": c.distance,
                "content": c.chunk.content,
            }
            for c in chunks
        ],
    }


@router.get(
    "/retrieval",
    response_model=RetrievalDebugResponse,
)
async def retrieval_debug(
    query: str = Query(
        ...,
        min_length=1,
    ),
    top_k: int = Query(
        5,
        ge=1,
        le=20,
    ),
    current_user=Depends(
        get_current_user,
    ),
    retrieval_service: RetrievalService = Depends(
        get_retrieval_service,
    ),
):

    results = await retrieval_service.retrieve(
        query=query,
        user_id=current_user.id,
        top_k=top_k,
    )

    return RetrievalDebugResponse(
        query=query,
        embedding_dimension=768,
        threshold=retrieval_service.default_similarity_threshold,
        retrieved=len(results),
        results=[
            RetrievalDebugResult(
                document_title=_document_title(result.chunk.document),
                chunk_id=result.chunk.id,
                chunk_index=result.chunk.chunk_index,
                token_count=result.chunk.token_count,
                distance=result.distance if result.distance is not None else 0.0,
                content=result.chunk.content,
            )
            for result in results
        ],
    )