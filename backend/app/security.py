from datetime import datetime, timedelta, timezone
from jose import jwt, JWTError
from fastapi import HTTPException, Header
from .config import settings
ALGORITHM='HS256'
def create_token(subject: str):
    return jwt.encode({'sub':subject,'exp':datetime.now(timezone.utc)+timedelta(hours=12)},settings.jwt_secret,algorithm=ALGORITHM)
def require_user(authorization: str|None=Header(default=None)):
    if not authorization or not authorization.startswith('Bearer '): raise HTTPException(401,'Authentication required')
    try:
        payload=jwt.decode(authorization[7:],settings.jwt_secret,algorithms=[ALGORITHM])
        return payload['sub']
    except (JWTError,KeyError): raise HTTPException(401,'Invalid or expired token')
