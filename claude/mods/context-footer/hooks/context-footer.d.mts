import type { Register } from "claude-code";

export type FooterPart = {
  text: string;
  color?: string;
  bold?: boolean;
};

export type FooterSegment = {
  rank: number;
  parts: FooterPart[];
  width: number;
  modes?: boolean;
  context?: boolean;
  cache?: boolean;
};

export type FooterReading = {
  model: string;
  effort?: string;
  tokens?: number;
  window?: number;
  percent: number;
  cache?: number;
  speed?: number;
};

export type FooterViewport = {
  columns: number;
  isFullscreen?: boolean;
};

export type FooterLayout = {
  rows: FooterSegment[][];
  width?: number;
};

export const register: Register;

export function visibleCache(totals: {
  input: number;
  create: number;
  read: number;
}): number | undefined;

export function footerLayout(
  reading: FooterReading,
  modes: readonly string[],
  viewport?: FooterViewport,
): FooterLayout;
