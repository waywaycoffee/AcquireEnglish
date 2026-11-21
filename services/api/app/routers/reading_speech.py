"""Reading narration contract; Aliyun voice implementation awaits the other machine's push."""
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from app.deps import get_current_user
from app.models import User
router = APIRouter(prefix='/reading', tags=['reading'])
class Speech(BaseModel):
    text: str = Field(min_length=1, max_length=500)
    voice: str = Field(min_length=1, max_length=128)
@router.get('/voices')
async def voices():
    return {'voices': [], 'provider': 'aliyun', 'configured': False, 'message': '等待已开发的阿里云音色实现接入'}
@router.post('/speech')
async def speech(body: Speech, user: User = Depends(get_current_user)):
    raise HTTPException(503, '阿里云音色待接入，文本阅读可正常使用')
