import type { APIRoute } from "astro";
import { pagePaths, sitemap } from "../lib/crawlers";

const files = Object.keys(import.meta.glob("./**/*.{astro,md}"));

export const GET: APIRoute = ({ site, url }) => new Response(sitemap(site ?? url, pagePaths(files)));
