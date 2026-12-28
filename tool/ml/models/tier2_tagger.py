"""Tier 2 non-generative box tagger & biaffine linker using prajjwal1/bert-mini (MIT).

Freezes word/position embeddings and bottom 2 BERT layers so pretrained English
semantics remain intact while avoiding synthetic-boilerplate memorization.
Supports arbitrary page lengths (no 512-box cap) via per-box encoding + 2D
relative spatial attention bias.
"""

from __future__ import annotations

import torch
import torch.nn as nn
from transformers import AutoConfig, AutoModel

from features.box_features import NUM_BOX_FEATURES, NUM_LINK_TYPES, NUM_ROLES
from models.tier1_tagger import BiaffineArcScorer, RelBiasTransformerLayer, Relative2DBias

TIER2_BASE_MODEL = "google/bert_uncased_L-4_H-256_A-4"
MAX_SUBWORDS_PER_BOX = 12


class Tier2BertMiniTaggerLinker(nn.Module):
    """Per-box bert-mini semantics fused with 2D layout Transformer and biaffine linker."""

    def __init__(
        self,
        model_name: str = TIER2_BASE_MODEL,
        num_box_features: int = NUM_BOX_FEATURES,
        num_roles: int = NUM_ROLES,
        num_link_types: int = NUM_LINK_TYPES,
        d_model: int = 256,
        n_heads: int = 8,
        n_layout_layers: int = 4,
        d_ff: int = 512,
        arc_dim: int = 128,
        link_dim: int = 64,
        dropout: float = 0.2,
        freeze_bottom_layers: int = 2,
        from_pretrained: bool = True,
    ) -> None:
        super().__init__()
        self.model_name = model_name
        self.d_model = d_model

        if from_pretrained:
            self.bert = AutoModel.from_pretrained(model_name)
        else:
            self.bert = AutoModel.from_config(AutoConfig.from_pretrained(model_name))
        bert_dim = int(self.bert.config.hidden_size)

        # Freeze embeddings and bottom transformer layers to preserve English semantics.
        for param in self.bert.embeddings.parameters():
            param.requires_grad = False
        if hasattr(self.bert, "encoder") and hasattr(self.bert.encoder, "layer"):
            for layer in self.bert.encoder.layer[:freeze_bottom_layers]:
                for param in layer.parameters():
                    param.requires_grad = False

        self.feat_mlp = nn.Sequential(
            nn.Linear(num_box_features, 128),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(128, 128),
        )
        self.fusion = nn.Sequential(
            nn.Linear(bert_dim + 128, d_model),
            nn.LayerNorm(d_model),
            nn.Dropout(dropout),
        )
        self.rel_bias = Relative2DBias(n_heads=n_heads, num_buckets=32)
        self.layers = nn.ModuleList(
            [RelBiasTransformerLayer(d_model, n_heads, d_ff, dropout=dropout) for _ in range(n_layout_layers)]
        )
        self.final_norm = nn.LayerNorm(d_model)

        self.role_head = nn.Linear(d_model, num_roles)
        self.root_vec = nn.Parameter(torch.randn(1, 1, d_model) * 0.02)
        self.arc_scorer = BiaffineArcScorer(d_model, hidden_dim=arc_dim, dropout=dropout)

        self.link_dep = nn.Sequential(nn.Linear(d_model, link_dim), nn.GELU())
        self.link_head = nn.Sequential(nn.Linear(d_model, link_dim), nn.GELU())
        self.link_cls = nn.Sequential(
            nn.Linear(link_dim * 3, link_dim),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(link_dim, num_link_types),
        )

    def encode_boxes(
        self,
        box_input_ids: torch.Tensor,
        box_attn_mask: torch.Tensor,
        box_mask: torch.Tensor,
        *,
        export_mode: bool = False,
    ) -> torch.Tensor:
        bsz, seqlen, sublen = box_input_ids.shape
        bert_dim = int(self.bert.config.hidden_size)
        if export_mode:
            flat_ids = box_input_ids.reshape(bsz * seqlen, sublen)
            flat_mask = box_attn_mask.reshape(bsz * seqlen, sublen)
            out = self.bert(input_ids=flat_ids, attention_mask=flat_mask).last_hidden_state
            m = flat_mask.unsqueeze(-1).to(out.dtype)
            pooled = (out * m).sum(dim=1) / m.sum(dim=1).clamp(min=1.0)
            return pooled.view(bsz, seqlen, bert_dim)

        # Training/PyTorch fast path: run BERT only on non-padded boxes!
        flat_valid = box_mask.reshape(-1)
        flat_ids = box_input_ids.reshape(bsz * seqlen, sublen)[flat_valid]
        flat_mask = box_attn_mask.reshape(bsz * seqlen, sublen)[flat_valid]
        out = self.bert(input_ids=flat_ids, attention_mask=flat_mask).last_hidden_state
        m = flat_mask.unsqueeze(-1).to(out.dtype)
        pooled_valid = (out * m).sum(dim=1) / m.sum(dim=1).clamp(min=1.0)

        pooled = pooled_valid.new_zeros((bsz * seqlen, bert_dim))
        pooled[flat_valid] = pooled_valid
        return pooled.view(bsz, seqlen, bert_dim)

    def encode(
        self,
        box_input_ids: torch.Tensor,
        box_attn_mask: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
        *,
        export_mode: bool = False,
    ) -> torch.Tensor:
        text_repr = self.encode_boxes(box_input_ids, box_attn_mask, mask, export_mode=export_mode)
        feat_repr = self.feat_mlp(box_feats)
        x = self.fusion(torch.cat([text_repr, feat_repr], dim=-1))

        rel_b = self.rel_bias(coords)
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
        heads = torch.cat([root_h, h], dim=1)
        safe_idx = head_indices.clamp(min=0, max=heads.size(1) - 1)
        gather_idx = safe_idx.unsqueeze(-1).expand(-1, -1, h.size(-1))
        chosen_head = torch.gather(heads, dim=1, index=gather_idx)
        dep_t = self.link_dep(h)
        head_t = self.link_head(chosen_head)
        return self.link_cls(torch.cat([dep_t, head_t, dep_t * head_t], dim=-1))

    def forward(
        self,
        box_input_ids: torch.Tensor,
        box_attn_mask: torch.Tensor,
        box_feats: torch.Tensor,
        coords: torch.Tensor,
        mask: torch.Tensor,
        gold_heads: torch.Tensor | None = None,
        *,
        export_mode: bool = False,
    ) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        bsz = box_input_ids.size(0)
        h = self.encode(box_input_ids, box_attn_mask, box_feats, coords, mask, export_mode=export_mode)
        role_logits = self.role_head(h)

        root_h = self.root_vec.expand(bsz, 1, -1)
        arc_logits = self.arc_scorer(h, root_h)
        key_mask = torch.cat([torch.ones((bsz, 1), dtype=torch.bool, device=mask.device), mask], dim=1)
        arc_logits = arc_logits.masked_fill(~key_mask.unsqueeze(1), -1e4)

        if gold_heads is not None:
            head_idx = gold_heads.masked_fill(gold_heads < 0, 0)
        else:
            head_idx = arc_logits.argmax(dim=-1)
        link_type_logits = self.score_link_types(h, root_h, head_idx)
        return role_logits, arc_logits, link_type_logits


def count_tier2_params(model: nn.Module) -> tuple[int, int]:
    total = sum(p.numel() for p in model.parameters())
    trainable = sum(p.numel() for p in model.parameters() if p.requires_grad)
    return total, trainable
