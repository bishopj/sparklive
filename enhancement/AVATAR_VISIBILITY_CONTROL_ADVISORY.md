# Avatar Visibility Control - Architectural Advisory

**Date**: 2026-12-18 | **Status**: Planning | **Complexity**: Medium | **Effort**: 2-3 weeks

## Executive Summary

Currently, all avatars in SparkLive are globally visible to all users. This advisory analyzes two approaches to implement selective visibility:

1. **Approach A (Public/Private)**: Users own avatars; can share with named individuals or keep private
2. **Approach B (Allowlist)**: Avatars are visible by default; hidden via server-side blocklist that can be toggled

**Recommendation**: **Approach A** is superior for long-term scalability and user control. However, Approach B offers a quicker interim solution if user authentication is not yet required.

---

## Current Architecture Analysis

### Avatar Discovery Flow

```
Client Browser
    ↓
GET /v1/studio/avatars  (web UI, studio.html)
    ↓
studio/api.py:list_avatars()
    ↓
studio/builder.py:list_studio_avatars(packs_root, banks_dir)
    ↓
Scan {packs_root}/*.json + {banks_dir}/*_wander_bank.safetensors
    ↓
Return: list[dict] with slug, name, created_at, ...
    ↓
Client: Renders all avatars in UI
```

### Key Files Involved

| File | Role |
|------|------|
| `studio/api.py:list_avatars()` | HTTP endpoint returning all avatars |
| `studio/builder.py:list_studio_avatars()` | Scans filesystem for avatar metadata |
| `studio/builder.py:removed_avatars()` | Already tracks deleted avatars in `.removed.json` |
| Avatar manifest (manifest.json) | Stores avatar metadata (slug, name, created_at, voice, clips) |
| Gateway authentication | **CURRENTLY ABSENT** - No user/session context |

### Avatar Metadata Structure

Each avatar's `manifest.json` contains:
```json
{
  "schema_version": 2,
  "slug": "alice",
  "name": "Alice",
  "created_at": "2026-12-17T10:57:24.355638+00:00",
  "pack_tier": "core",
  ...
}
```

**Currently**: No `owner`, `visibility`, `shared_with`, or `created_by` fields.

### Current User Context

**Critical Finding**: SparkLive has **NO authentication layer**:
- No session tokens
- No user identity in requests
- No user database
- All requests treated as anonymous
- Gateway URL: typically `ws://localhost:7001` (local development)

---

## Approach A: Public/Private with User Ownership

### Architecture

```
Avatar Manifest (manifest.json)
├── ...existing fields...
└── visibility:
    ├── mode: "public" | "private" | "shared"
    ├── owner: "alice@example.com"  [NEW]
    ├── shared_with: ["bob@example.com", "charlie@example.com"]  [NEW]
    └── created_by: "alice@example.com"  [NEW]
```

### Changes Required

#### 1. **Add User Authentication Layer** (1 week)
   - Add optional JWT token support to gateway
   - Extract user identity from request header or cookie
   - Fallback to anonymous if not authenticated
   - **Impact**: 
     - Add `get_user_context(request)` helper to gateway
     - Optional: integrate with OpenID Connect / OAuth2
     - For MVP: simple token-to-email mapping (hardcoded or file-based)

#### 2. **Extend Avatar Manifest** (1-2 days)
   - Add fields to `manifest.json`:
     ```json
     {
       "owner": "creator@example.com",
       "created_by": "creator@example.com",
       "visibility": "public",
       "shared_with": [],
       "created_at": "2026-12-17T10:57:24.355638+00:00"
     }
     ```
   - Migrate existing avatars: set `owner = "public"`, `visibility = "public"` (backward compatible)
   - Update `studio/builder.py:list_studio_avatars()` to read these fields

#### 3. **Filter Avatars in `list_studio_avatars()`** (3-5 days)
   - Modify signature: `list_studio_avatars(packs_root, banks_dir, user_email=None)`
   - Logic:
     ```python
     def list_studio_avatars(packs_root, banks_dir, user_email=None):
         avatars = []
         for avatar in _scan_avatars(packs_root, banks_dir):
             if avatar["visibility"] == "public":
                 avatars.append(avatar)
             elif user_email is None:
                 # Unauthenticated user sees only public avatars
                 continue
             elif user_email == avatar["owner"]:
                 # Owner sees their own avatar
                 avatars.append(avatar)
             elif user_email in avatar.get("shared_with", []):
                 # Shared user sees shared avatar
                 avatars.append(avatar)
         return avatars
     ```

#### 4. **Update API Endpoints** (1 week)
   - `GET /v1/studio/avatars`: Pass user context, filter results
   - `POST /v1/studio/build`: Set `owner` to creating user
   - `POST /v1/studio/avatars/{slug}/share`: New endpoint to add users to `shared_with`
   - `POST /v1/studio/avatars/{slug}/unshare`: Remove user from `shared_with`
   - `POST /v1/studio/avatars/{slug}/visibility`: Change visibility mode

#### 5. **Update Web UI** (1-2 weeks)
   - Display avatar owner
   - Show "Shared with: bob, charlie" indicator
   - Add "Share" button in avatar card
   - Add visibility dropdown (Public / Private / Shared)
   - Warn if user owns 0 avatars (they won't see any)

#### 6. **Update Create/Delete Logic** (3-5 days)
   - `build_avatar_pack()`: Accept and store owner
   - `remove_avatar()`: Only allow owner or admin to delete
   - Update all avatar creation paths

#### 7. **Persist Sharing** (1-2 days)
   - Add `.shared.json` mapping (optional, if many-to-many sharing needed):
     ```json
     {
       "alice-avatar": ["bob@example.com", "charlie@example.com"],
       "bob-avatar": ["alice@example.com"]
     }
     ```
   - Or keep in manifest (simpler for MVP)

### Benefits
✅ **Full user control**: Own, share, keep private  
✅ **Scales**: Works for 1-100+ users  
✅ **Reversible**: Shareable links, audit trail possible  
✅ **SaaS-ready**: Can enforce per-tenant isolation later  

### Drawbacks
❌ **Requires auth layer**: Can't launch without it  
❌ **More complex**: 2-3 weeks effort  
❌ **Breaking change**: Existing flows assume no auth  
❌ **User management**: Need to handle new users, invitations  

### Implementation Timeline
- **Week 1**: Auth layer (JWT/token), manifest schema
- **Week 2**: Filter logic, API endpoints, sharing endpoints
- **Week 3**: UI, testing, edge cases

---

## Approach B: Server-Side Allowlist (Hidden by Default)

### Architecture

```
Hidden Avatars Blocklist
├── .hidden.json (server-side file)
├── Contains: ["alice-avatar", "bob-avatar", ...]
└── Can be toggled on/off per avatar, persisted to file
```

### Changes Required

#### 1. **Add Blocklist File** (1 day)
   - Create `{packs_root}/.hidden.json`:
     ```json
     {
       "hidden": ["alice-avatar", "bob-avatar"],
       "version": 1,
       "last_updated": "2026-12-18T10:14:56.102+11:00"
     }
     ```
   - Modeled on existing `.removed.json` pattern

#### 2. **Modify `list_studio_avatars()`** (1-2 days)
   - Add: `hidden = load_hidden_avatars(packs_root)`
   - Filter: `if avatar["slug"] not in hidden: avatars.append(avatar)`

#### 3. **New Admin Endpoints** (2-3 days)
   - `GET /v1/admin/avatars/visibility`: List all avatars + hidden status
   - `POST /v1/admin/avatars/{slug}/hide`: Add to blocklist
   - `POST /v1/admin/avatars/{slug}/show`: Remove from blocklist
   - **Security**: Require admin token or localhost-only

#### 4. **Admin UI** (optional, 2-3 days)
   - Add `/v1/admin/avatars` page
   - Toggle buttons per avatar
   - Shows hidden count

#### 5. **Persistence** (1 day)
   - Load/save `.hidden.json` atomically
   - Handle concurrent access

### Benefits
✅ **Quick to implement**: 3-5 days  
✅ **No auth required**: Works in existing system  
✅ **Simple UX**: Just toggle on/off  
✅ **Reversible**: Blocklist is a data file  

### Drawbacks
❌ **No user control**: Only admins can hide  
❌ **Poor UX**: Users can't hide their own avatars  
❌ **Not scalable**: One global list for all users  
❌ **No sharing**: Can't share with individuals  
❌ **No audit trail**: Who hid what, when?  

### Implementation Timeline
- **Day 1**: `.hidden.json` persistence layer
- **Day 2**: Filter logic in `list_studio_avatars()`
- **Day 3-4**: Admin endpoints + tests
- **Day 5** (optional): Admin UI

---

## Comparison Matrix

| Requirement | Approach A | Approach B |
|-------------|-----------|-----------|
| **User owns avatars** | ✅ Yes | ❌ No |
| **Share with individuals** | ✅ Yes | ❌ No |
| **Quick to implement** | ❌ 2-3 wks | ✅ 3-5 days |
| **Requires authentication** | ✅ Yes | ❌ No |
| **Scales to 100+ users** | ✅ Yes | ⚠️ Limited |
| **Admin controls** | ✅ Full | ✅ Partial |
| **Non-breaking** | ❌ Schema change | ✅ Optional file |
| **Audit trail** | ✅ Possible | ❌ No |
| **SaaS-ready** | ✅ Yes | ❌ No |

---

## Hybrid Approach (Recommended for MVP)

### Phase 1 (This Sprint): Approach B
- **Effort**: 3-5 days
- **Deliverable**: Admin can hide avatars via endpoint
- **Benefit**: Users get immediate control over what shows
- **Implementation**: Just add `.hidden.json` blocklist

### Phase 2 (Next Sprint): Add Auth Foundation
- **Effort**: 1 week
- **Deliverable**: JWT token support, user context extraction
- **Benefit**: Paves way for user-owned avatars

### Phase 3 (Following Sprint): Full Approach A
- **Effort**: 1-2 weeks
- **Deliverable**: User ownership, sharing, permissions
- **Benefit**: Users own their avatars, full control

**Timeline**: 3-4 weeks total, incremental value delivery

---

## Implementation Details

### Option A.1: Quick Auth (No External Service)

If you want Approach A but want to avoid complex OAuth2:

```python
# gateway/auth.py (NEW)
def get_user_email(request: web.Request) -> str | None:
    """Extract user email from request."""
    # Method 1: Authorization header
    auth = request.headers.get("Authorization", "")
    if auth.startswith("Bearer "):
        token = auth[7:]
        return _validate_token_simple(token)
    
    # Method 2: Cookie
    cookie_token = request.cookies.get("sparklive-user")
    if cookie_token:
        return _validate_token_simple(cookie_token)
    
    # Method 3: Dev mode
    if os.environ.get("SPARKLIVE_DEV_USER"):
        return os.environ["SPARKLIVE_DEV_USER"]
    
    return None

def _validate_token_simple(token: str) -> str | None:
    """Validate token against hardcoded map (dev) or external service."""
    # For MVP: hardcoded mapping
    TOKEN_MAP = {
        "token-alice": "alice@example.com",
        "token-bob": "bob@example.com",
    }
    return TOKEN_MAP.get(token)
```

**Cost**: ~100 lines, no external dependencies, works immediately.

### Option A.2: Stateless JWT (Better)

```python
import jwt
import os

def get_user_email(request: web.Request) -> str | None:
    """Decode JWT token from Authorization header."""
    auth = request.headers.get("Authorization", "")
    if not auth.startswith("Bearer "):
        return None
    
    token = auth[7:]
    try:
        payload = jwt.decode(
            token,
            os.environ.get("SPARKLIVE_JWT_SECRET", "dev-secret"),
            algorithms=["HS256"]
        )
        return payload.get("email")
    except jwt.InvalidTokenError:
        return None
```

**Cost**: ~100 lines + PyJWT dependency, standard JWT format, deployable to production.

### Option B: Minimal Hidden Avatars

```python
# studio/builder.py (MODIFY)

def load_hidden_avatars(packs_root: Path) -> set[str]:
    """Load list of hidden avatar slugs."""
    try:
        data = json.loads((packs_root / ".hidden.json").read_text())
        return set(data.get("hidden", []))
    except (OSError, ValueError):
        return set()

def hide_avatar(packs_root: Path, slug: str) -> None:
    """Add avatar to hidden list."""
    hidden = load_hidden_avatars(packs_root)
    if slug not in hidden:
        hidden.add(slug)
        (packs_root / ".hidden.json").write_text(
            json.dumps({
                "hidden": sorted(hidden),
                "last_updated": datetime.now().isoformat()
            }, indent=2)
        )

def show_avatar(packs_root: Path, slug: str) -> None:
    """Remove avatar from hidden list."""
    hidden = load_hidden_avatars(packs_root)
    if slug in hidden:
        hidden.discard(slug)
        (packs_root / ".hidden.json").write_text(
            json.dumps({
                "hidden": sorted(hidden),
                "last_updated": datetime.now().isoformat()
            }, indent=2)
        )

# Modify list_studio_avatars()
def list_studio_avatars(packs_root: Path, banks_dir: Path, include_hidden: bool = False) -> list[dict[str, Any]]:
    avatars = []
    hidden = set() if include_hidden else load_hidden_avatars(packs_root)
    
    # ... existing scan logic ...
    
    for avatar in avatars:
        if avatar["slug"] not in hidden:
            filtered_avatars.append(avatar)
    
    return filtered_avatars if not include_hidden else avatars
```

**Cost**: ~60 lines, integrates cleanly with existing code.

---

## Migration Path

### For Existing Avatars (Approach A)

```python
def migrate_manifest_for_visibility(manifest_path: Path) -> None:
    """Add visibility fields to existing manifest.json files."""
    manifest = json.loads(manifest_path.read_text())
    
    # Only add if missing
    if "owner" not in manifest:
        manifest["owner"] = "public"  # Backward compatible
    if "visibility" not in manifest:
        manifest["visibility"] = "public"
    if "shared_with" not in manifest:
        manifest["shared_with"] = []
    if "created_by" not in manifest:
        manifest["created_by"] = manifest.get("owner")
    
    manifest_path.write_text(json.dumps(manifest, indent=2))
```

**Migration**: One-time scan of all avatars, adds visibility fields with safe defaults.

---

## Security Considerations

### Approach A Risks
- **Who sets visibility?** Only avatar owner, or any authenticated user?
  - **Recommendation**: Only avatar owner
- **Share with whom?** Need email validation
  - **Recommendation**: Whitelist known users, or require invite acceptance
- **Can deleted users still see?** Need periodic cleanup of `shared_with`
  - **Recommendation**: Annual audit of shared avatars

### Approach B Risks
- **Who can hide?** Need admin token or localhost-only check
  - **Recommendation**: Environment variable `SPARKLIVE_ADMIN_TOKEN` + header validation
- **Can users see they're hidden?** Not obvious from client perspective
  - **Recommendation**: Add `/v1/studio/avatars?include_hidden=true` for admins only

---

## Recommended Implementation Path

### **For Immediate Deployment (This Week)**:
1. **Implement Approach B** (blocklist)
   - Add `.hidden.json` file
   - Modify `list_studio_avatars()` to skip hidden
   - Add `/v1/admin/avatars/{slug}/hide` and `/show` endpoints
   - **Effort**: 2-3 days
   - **Result**: Admins can hide any avatar; users see it gone

### **For Next Sprint**:
2. **Add Auth Foundation** (Approach A, Phase 2)
   - Implement `get_user_email()` helper
   - Add JWT token support
   - **Effort**: 3-5 days
   - **Result**: Requests now carry user identity

### **For Following Sprint**:
3. **Full User Ownership** (Approach A, Phase 3)
   - Extend manifest with owner/visibility/shared_with
   - Implement permission checks in all avatar operations
   - Add sharing UI
   - **Effort**: 1-2 weeks
   - **Result**: Users own and control avatar visibility

---

## Decision Matrix for Your Team

**Choose Approach B if:**
- You need this implemented this week
- You don't want to add auth yet
- Your deployment is small (<10 users)
- Admins can manually manage visibility

**Choose Approach A if:**
- You can wait 2-3 weeks
- You want to build a scalable, production-ready system
- Multiple teams/users will co-use the system
- You want audit trail and legal compliance

**Choose Hybrid if:**
- You want something available now (B) + better later (A)
- You can afford incremental development
- You want to validate user auth approach before full commitment

---

## Files to Modify / Create

### Approach B (Minimal)
```
studio/
  ├── builder.py
  │   ├── load_hidden_avatars()           [NEW]
  │   ├── hide_avatar()                   [NEW]
  │   ├── show_avatar()                   [NEW]
  │   └── list_studio_avatars()           [MODIFY]
  └── api.py
      ├── api_hide_avatar()               [NEW]
      ├── api_show_avatar()               [NEW]
      └── api_admin_avatars()             [NEW]

gateway/
  └── webrtc_gateway.py
      └── Mount /v1/admin/* routes        [MODIFY]
```

### Approach A (Full)
```
gateway/
  ├── auth.py                             [NEW] ~100-200 lines
  └── webrtc_gateway.py
      ├── get_user_context() helper       [NEW]
      └── Pass user to studio endpoints   [MODIFY]

studio/
  ├── builder.py
  │   ├── list_studio_avatars()           [MODIFY] - add user filter
  │   └── build_avatar_pack()             [MODIFY] - set owner
  ├── api.py
  │   ├── list_avatars()                  [MODIFY] - pass user context
  │   ├── api_share_avatar()              [NEW]
  │   ├── api_unshare_avatar()            [NEW]
  │   ├── api_set_visibility()            [NEW]
  │   └── api_build()                     [MODIFY] - set owner
  └── permissions.py                      [NEW] ~100-150 lines

web/
  └── studio.html
      └── Avatar card UI                  [MODIFY] - owner, share button, visibility
```

---

## Testing Strategy

### Approach B
```python
# tests/test_avatar_visibility.py
def test_load_hidden_avatars():
    """Hidden avatars file is loaded correctly."""
    
def test_hide_avatar_adds_to_blocklist():
    """Hiding an avatar prevents it from appearing in list."""
    
def test_show_avatar_removes_from_blocklist():
    """Showing an avatar makes it visible again."""
    
def test_admin_hide_endpoint():
    """POST /v1/admin/avatars/{slug}/hide requires admin token."""
```

### Approach A
```python
# tests/test_avatar_ownership.py
def test_authenticated_user_sees_own_avatars():
    """User alice@example.com sees avatars with owner='alice@example.com'."""
    
def test_anonymous_user_sees_public_only():
    """Unauthenticated requests return only visibility='public' avatars."""
    
def test_shared_avatar_visible_to_recipient():
    """User bob@example.com sees avatar shared in shared_with list."""
    
def test_private_avatar_hidden_from_others():
    """Alice's private avatar doesn't appear for Bob."""
    
def test_owner_cannot_modify_other_avatars():
    """Alice cannot change Bob's avatar owner field."""
```

---

## Deployment Checklist

### Approach B
- [ ] Create `.hidden.json` file template
- [ ] Add `hide_avatar()`, `show_avatar()` functions
- [ ] Modify `list_studio_avatars()` to filter
- [ ] Add `/v1/admin/avatars/{slug}/hide` endpoint
- [ ] Add `/v1/admin/avatars/{slug}/show` endpoint
- [ ] Add admin token check to endpoints
- [ ] Test with 5+ avatars, verify filtering works
- [ ] Document admin API in README

### Approach A (Phase 1: Auth)
- [ ] Add `gateway/auth.py` with JWT support
- [ ] Add `get_user_email(request)` helper
- [ ] Update `studio/api.py:list_avatars()` to pass user
- [ ] Test with valid token, invalid token, no token
- [ ] Document token format in deployment guide

### Approach A (Phase 2: Ownership)
- [ ] Migrate existing manifests with `migrate_manifest_for_visibility()`
- [ ] Modify `list_studio_avatars()` to filter by ownership
- [ ] Add `shared_with` logic
- [ ] Add `/v1/studio/avatars/{slug}/share` endpoint
- [ ] Add `/v1/studio/avatars/{slug}/visibility` endpoint
- [ ] Update `build_avatar_pack()` to set owner
- [ ] Update delete logic to check ownership
- [ ] Test: create as alice, verify hidden from bob, share with bob, verify visible
- [ ] Update web UI to show owner + share button
- [ ] Add permission error responses (403 Forbidden)

---

## Open Questions for Your Team

1. **Auth approach**: Would you prefer JWT tokens, OAuth2, or a simple dev-only token map?
2. **Sharing model**: Should users require an invite to share, or just provide their email?
3. **Deployment timeline**: Can you wait 2-3 weeks for the full solution, or do you need something this week?
4. **Admin override**: Should admins be able to modify other users' avatars, or only their own?
5. **Multi-user**: How many concurrent users do you expect? (This affects caching strategy)
6. **Backward compatibility**: Can existing avatars be migrated transparently, or do you need a gradual rollout?

---

## Summary & Recommendation

| Aspect | B (Quick) | A (Full) |
|--------|-----------|----------|
| **Effort** | 2-3 days | 2-3 weeks |
| **User Control** | Low (admins only) | High (users own) |
| **Scalability** | Low (<10 users) | High (100+ users) |
| **Future-proof** | ⚠️ Limited | ✅ Full |
| **Recommendation** | **Short-term** | **Long-term** |

**→ Implement B now, A in next sprint. Best of both worlds.**

