# Avatar Export/Import - Quick Reference

**Status**: Advisory Complete | **Files Created**: 2 (Part 1 & 2)

## What This Enables

Users can now:
1. **Export** a complete avatar → `.sparklive-studio` or `.sparklive-full` file
2. **Import** that file on another machine → Fully functional avatar
3. **Share** avatars without re-creating them
4. **Backup** production avatars for disaster recovery

## Two Export Tiers

| Aspect | Studio | Full |
|--------|--------|------|
| **What** | Source files only | Compiled + source |
| **Size** | 16-17 MB | 50-70 MB |
| **Portable** | 100% | Limited (model-dependent) |
| **On Import** | 30-60s (compile) | 5-10s (copy) |
| **Use Case** | Sharing, version control | Same-model migration |

## Architecture

**Export Flow**:
```
Avatar directory → Normalize paths → ZIP → Stream to client
```

**Import Flow**:
```
ZIP upload → Extract → Validate → Rewrite paths → 
[Studio: Compile] OR [Full: Copy banks] → Register → Ready
```

## Key Files

| File | Lines | Purpose |
|------|-------|---------|
| Part 1 | ~19K | Architecture, storage structure, strategy |
| Part 2 | ~20K | Code examples, versioning, testing |

## Implementation Checklist

### Phase 1 (1 week)
- [ ] `studio/export.py` (~300 lines)
- [ ] `studio/import.py` (~400 lines)
- [ ] `studio/api.py` additions (3 endpoints)
- [ ] Basic unit + integration tests

### Phase 2 (1 week)
- [ ] Full tier export (banks + glitclips)
- [ ] Model version compatibility checking
- [ ] Path rewriting + registers.json fixes
- [ ] Conflict detection (rename/overwrite/merge)

### Phase 3 (1 week)
- [ ] UI integration (export/import buttons)
- [ ] Batch export (multiple avatars)
- [ ] Advanced error recovery
- [ ] Performance optimization

## No New Dependencies

Uses only Python stdlib:
- `zipfile` (ZIP creation/extraction)
- `json` (metadata)
- `pathlib` (file paths)
- `hashlib` (validation, optional)

Integrates with existing:
- `tools/compile_entity_pack.py` (for studio tier compilation)
- Glitter engine registration (/v1/live/register_entity)

## Critical Implementation Notes

1. **Path Normalization**: Convert `/state/avatars/{slug}-avatar/X` ↔ relative `X`
2. **Voice Registers**: Rewrite absolute paths in registers.json on import
3. **Conflict Handling**: Support rename/overwrite/fail strategies
4. **Model Versioning**: Store Drama 3/LTX versions in METADATA.json; warn on mismatch
5. **Glitclip Stability**: For studio tier, regenerate from MP4; for full, verify compatibility

## Performance Targets

| Operation | Time | Blocking |
|-----------|------|----------|
| Export studio | 1-2s | No (async executor) |
| Export full | 2-3s | No |
| Import studio | 30-60s | No (background job) |
| Import full | 5-10s | No |

## Risk Assessment

| Risk | Mitigation |
|------|-----------|
| Path issues | Normalize on export, rewrite on import |
| Model incompatibility | Version matrix in METADATA.json + warnings |
| Slug conflicts | Auto-rename or configurable strategy |
| Corrupted ZIP | Validate CRC, skip corrupted files |
| .safetensors compatibility | Store LTX version, re-generate if needed |

**Overall**: Low risk—no breaking changes, fully reversible (copy files only).

## Testing Strategy

**Unit Tests**:
- Path normalization
- ZIP creation/extraction
- Manifest validation
- Conflict detection

**Integration Tests**:
- Full roundtrip: export alice → import → verify works
- Rename on conflict
- Compilation (studio tier)
- Bank verification (full tier)

**Manual Tests**:
- CLI via curl
- UI (future phase)
- Cross-machine imports

## Next Steps

1. Review advisory for feedback
2. Start Phase 1 implementation
3. Run internal testing with 2-3 avatars
4. Collect user feedback before Phase 2

## Documents Location

```
/workspace/sparklive/enhancement/
├── AVATAR_EXPORT_IMPORT_ADVISORY_PART1.md  (Architecture + strategy)
└── AVATAR_EXPORT_IMPORT_ADVISORY_PART2.md  (Code + versioning + rollout)
```

---

**Ready for implementation. No action items until approval.**

