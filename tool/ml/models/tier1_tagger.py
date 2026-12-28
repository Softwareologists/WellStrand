"""Tier 1 box tagger and pairwise biaffine row/section linker (~2.8M params).

Supports arbitrary page lengths (no 512-box truncation) via 2D relative
spatial attention bias computed directly from normalized box coordinates.
"""

from __future__ import annotations

import math

import torch
import torch.nn as nn
import torch.nn.functional as F

from features.box_features import NUM_BOX_FEATURES, NUM_HASH_BUCKETS, NUM_LINK_TYPES, NUM_ROLES


class Relative2DBias(nn.Module):
    """Per-head attention bias from quantized signed log relative (dx, dy)."""

    def __init__(self, n_heads: int, num_buckets: int = 32) -> None:
        super().__init__()
        self.num_buckets = num_buckets
        self.half = num_buckets // 2
        self.dx_bias = nn.Embedding(num_buckets, n_heads)
        self.dy_bias = nn.Embedding(num_buckets, n_heads)
        nn.init.zeros_(self.dx_bias.weight)
        nn.init.zeros_(self.dy_bias.weight)

    def _bucket(self, delta: torch.Tensor) -> torch.Tensor:
        # delta in [-1, 1]; map magnitude with log1p scaling into [0, half-1]
        sign = (delta >= 0).long()
        mag = torch.log1p(delta.abs() * 64.0) / math.log1p(64.0)
        b = (mag * (self.half - 1)).round().long().clamp(0, self.half - 1)
        idx = torch.where(sign > 0, self.half + b, (self.half - 1) - b)
        return idx.clamp(0, self.num_buckets - 1)

    def forward(self, coords: torch.Tensor) -> torch.Tensor:
        # coords: [B, N, 4] (cx, cy, bw, bh)
        cx = coords[:, :, 0]
        cy = coords[:, :, 1]
        dx = cx.unsqueeze(1) - cx.unsqueeze(2)  # [B, N, N]
        dy = cy.unsqueeze(1) - cy.unsqueeze(2)  # [B, N, N]
        bx = self.dx_bias(self._bucket(dx))  # [B, N, N, H]
        by = self.dy_bias(self._bucket(dy))  # [B, N, N, H]
        return (bx + by).permute(0, 3, 1, 2).contiguous()  # [B, H, N, N]


class RelBiasTransformerLayer(nn.Module):
    """Pre-norm Transformer encoder layer with additive 2D spatial attention bias."""

    def __init__(self, d_model: int, n_heads: int, d_ff: int, dropout: float = 0.1) -> None:
        super().__init__()
        assert d_model % n_heads == 0
        self.n_heads = n_heads
        self.head_dim = d_model // n_heads
        self.scale = self.head_dim**-0.5

        self.norm1 = nn.LayerNorm(d_model)
        self.qkv = nn.Linear(d_model, 3 * d_model)
        self.out_proj = nn.Linear(d_model, d_model)
        self.attn_drop = nn.Dropout(dropout)
        self.resid_drop = nn.Dropout(dropout)

        self.norm2 = nn.LayerNorm(d_model)
        self.ff = nn.Sequential(
            nn.Linear(d_model, d_ff),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(d_ff, d_model),
            nn.Dropout(dropout),
        )

    def forward(
        self,
        x: torch.Tensor,
        rel_bias: torch.Tensor,
        attn_mask: torch.Tensor,
    ) -> torch.Tensor:
        bsz, seqlen, d_model = x.shape
        h = self.norm1(x)
        qkv = self.qkv(h).view(bsz, seqlen, 3, self.n_heads, self.head_dim).permute(2, 0, 3, 1, 4)
        q, k, v = qkv[0], qkv[1], qkv[2]

        scores = torch.matmul(q, k.transpose(-2, -1)) * self.scale + rel_bias
        scores = scores.masked_fill(~attn_mask, -1e4)
        probs = torch.softmax(scores, dim=-1)
        probs = self.attn_drop(probs)

        ctx = torch.matmul(probs, v).transpose(1, 2).contiguous().view(bsz, seqlen, d_model)
        x = x + self.resid_drop(self.out_proj(ctx))
        x = x + self.ff(self.norm2(x))
        return x


class BiaffineArcScorer(nn.Module):
    """Deep Biaffine attention scorer returning [B, N, N+1] (index 0 = root)."""

    def __init__(self, in_dim: int, hidden_dim: int = 128, dropout: float = 0.1) -> None:
        super().__init__()
        self.mlp_dep = nn.Sequential(nn.Linear(in_dim, hidden_dim), nn.GELU(), nn.Dropout(dropout))
        self.mlp_head = nn.Sequential(nn.Linear(in_dim, hidden_dim), nn.GELU(), nn.Dropout(dropout))
        self.U = nn.Parameter(torch.empty(hidden_dim, hidden_dim))
        self.w_dep = nn.Linear(hidden_dim, 1, bias=False)
        self.w_head = nn.Linear(hidden_dim, 1, bias=True)
        nn.init.xavier_uniform_(self.U)

    def forward(self, h: torch.Tensor, root_h: torch.Tensor) -> torch.Tensor:
        # h: [B, N, D], root_h: [B, 1, D]
        heads = torch.cat([root_h, h], dim=1)  # [B, N+1, D]
        dep_f = self.mlp_dep(h)  # [B, N, H]
        head_f = self.mlp_head(heads)  # [B, N+1, H]
        bilinear = torch.matmul(torch.matmul(dep_f, self.U), head_f.transpose(-2, -1))
        linear = self.w_dep(dep_f) + self.w_head(head_f).transpose(-2, -1)
        return bilinear + linear


class Tier1BoxTaggerLinker(nn.Module):
    """Compact box role tagger + root-augmented biaffine arc & link-type linker."""

    def __init__(
        self,
        num_buckets: int = NUM_HASH_BUCKETS,
        num_box_features: int = NUM_BOX_FEATURES,
        num_roles: int = NUM_ROLES,
        num_link_types: int = NUM_LINK_TYPES,
        emb_dim: int = 128,
        d_model: int = 192,
        n_heads: int = 6,
        n_layers: int = 5,
        d_ff: int = 512,
        arc_dim: int = 128,
        link_dim: int = 64,
        dropout: float = 0.1,
    ) -> None:
        super().__init__()
        self.d_model = d_model
        self.ngram_emb = nn.Embedding(num_buckets, emb_dim, padding_idx=0)
        self.feat_mlp = nn.Sequential(
            nn.Linear(num_box_features, emb_dim),
            nn.GELU(),
            nn.Linear(emb_dim, emb_dim),
        )
        self.fusion = nn.Sequential(
            nn.Linear(emb_dim * 2, d_model),
            nn.LayerNorm(d_model),
            nn.Dropout(dropout),
        )
        self.rel_bias = Relative2DBias(n_heads=n_heads, num_buckets=32)
        self.layers = nn.ModuleList(
            [RelBiasTransformerLayer(d_model, n_heads, d_ff, dropout=dropout) for _ in range(n_layers)]
        )
        self.final_norm = nn.LayerNorm(d_model)

        self.role_head = nn.Linear(d_model, num_roles)
        self.root_vec = nn.Parameter(torch.randn(1, 1, d_model) * 0.02)
        self.arc_scorer = BiaffineArcScorer(d_model, hidden_dim=arc_dim, dropout=dropout)

        # O(N) link-type head over gathered (dep, head) representations.
        self.link_dep = nn.Sequential(nn.Linear(d_model, link_dim), nn.GELU())
        self.link_head = nn.Sequential(nn.Linear(d_model, link_dim), nn.GELU())
        self.link_cls = nn.Sequential(
            nn.Linear(link_dim * 3, link_dim),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(link_dim, num_link_types),
        )

    def encode(
        self,
        ngram_ids: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
    ) -> torch.Tensor:
        # Masked mean pooling over hashed n-grams (ONNX-friendly, no EmbeddingBag).
        emb = self.ngram_emb(ngram_ids)  # [B, N, K, E]
        tok_mask = (ngram_ids != 0).unsqueeze(-1).to(emb.dtype)
        denom = tok_mask.sum(dim=2).clamp(min=1.0)
        text_repr = (emb * tok_mask).sum(dim=2) / denom

        feat_repr = self.feat_mlp(box_feats)
        x = self.fusion(torch.cat([text_repr, feat_repr], dim=-1))

        rel_b = self.rel_bias(coords)
        # Key padding mask: [B, 1, 1, N] True for valid keys.
        attn_mask = mask.unsqueeze(1).unsqueeze(2)
        for layer in self.layers:
            x = layer(x, rel_b, attn_mask)
        return self.final_norm(x)

    def score_link_types(
        self,
        h: torch.Tensor,
        root_h: torch.Tensor,
        head_indices: torch.Tensor,
    ) -> torch.Tensor:
        heads = torch.cat([root_h, h], dim=1)  # [B, N+1, D]
        safe_idx = head_indices.clamp(min=0, max=heads.size(1) - 1)
        gather_idx = safe_idx.unsqueeze(-1).expand(-1, -1, h.size(-1))
        chosen_head = torch.gather(heads, dim=1, index=gather_idx)  # [B, N, D]
        dep_t = self.link_dep(h)
        head_t = self.link_head(chosen_head)
        return self.link_cls(torch.cat([dep_t, head_t, dep_t * head_t], dim=-1))

    def forward(
        self,
        ngram_ids: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
        gold_heads: torch.Tensor | None = None,
    ) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        bsz = ngram_ids.size(0)
        h = self.encode(ngram_ids, box_feats, coords, mask)
        role_logits = self.role_head(h)

        root_h = self.root_vec.expand(bsz, 1, -1)
        arc_logits = self.arc_scorer(h, root_h)
        # Mask invalid target box positions (index 0 = root is always valid).
        key_mask = torch.cat([torch.ones((bsz, 1), dtype=torch.bool, device=mask.device), mask], dim=1)
        arc_logits = arc_logits.masked_fill(~key_mask.unsqueeze(1), -1e4)

        if gold_heads is not None:
            head_idx = gold_heads.masked_fill(gold_heads < 0, 0)
        else:
            head_idx = arc_logits.argmax(dim=-1)
        link_type_logits = self.score_link_types(h, root_h, head_idx)
        return role_logits, arc_logits, link_type_logits


def count_parameters(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters() if p.requires_grad)
