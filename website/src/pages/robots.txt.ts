import type { APIRoute } from "astro";
import { robots } from "../lib/crawlers";

export const GET: APIRoute = ({ site, url }) => new Response(robots(site ?? url));
