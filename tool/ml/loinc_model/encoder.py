"""Compact permissive-license bi-encoder with 256-dim L2-normalized projection."""

from __future__ import annotations

import torch
import torch.nn as nn
import torch.nn.functional as F
from transformers import AutoConfig, AutoModel

DEFAULT_BASE_MODEL = "TaylorAI/bge-micro-v2"


class LoincBiEncoder(nn.Module):
    """Mean-pooled Transformer encoder + linear projection to L2-normalized 256-d vectors."""

    def __init__(
        self,
        model_name: str = DEFAULT_BASE_MODEL,
        proj_dim: int = 256,
        *,
        from_pretrained: bool = True,
    ) -> None:
        super().__init__()
        self.model_name = model_name
        self.proj_dim = proj_dim
        if from_pretrained:
            self.backbone = AutoModel.from_pretrained(model_name)
            hidden_size = int(self.backbone.config.hidden_size)
        else:
            cfg = AutoConfig.from_pretrained(model_name)
            self.backbone = AutoModel.from_config(cfg)
            hidden_size = int(cfg.hidden_size)
        self.proj = nn.Linear(hidden_size, proj_dim, bias=False)
        # Initialize projection near orthogonal/identity when shrinking.
        nn.init.xavier_uniform_(self.proj.weight)
        # Calibrated binary logit parameters (used only during training).
        self.bin_scale = nn.Parameter(torch.tensor(12.0))
        self.bin_bias = nn.Parameter(torch.tensor(-6.0))

    def forward(self, input_ids: torch.Tensor, attention_mask: torch.Tensor) -> torch.Tensor:
        out = self.backbone(input_ids=input_ids, attention_mask=attention_mask)
        token_emb = out.last_hidden_state  # [B, T, H]
        mask = attention_mask.unsqueeze(-1).to(token_emb.dtype)
        summed = (token_emb * mask).sum(dim=1)
        denom = mask.sum(dim=1).clamp(min=1e-6)
        pooled = summed / denom
        projected = self.proj(pooled)
        return F.normalize(projected, p=2, dim=-1)


def count_trainable_params(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters() if p.requires_grad)
