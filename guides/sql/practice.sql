---
layout: null
permalink: /guides/sql/practice.sql
sitemap: false
---
-- SQL Concepts | PostgreSQL workbook
-- Run the setup once in a new session, then try the queries in any order.
-- All amounts are in dollars. Times use the store's local clock.
-- Lesson sequence: {{ site.data.sql.tutorial.source }}

{{ site.data.sql.tutorial.setup }}
{% for level in site.data.sql.tutorial.levels -%}
-- {{ level.title }}
{% for lesson in level.lessons %}
-- {{ lesson.number }}. {{ lesson.title }}
-- {{ lesson.task }}
{{ lesson.sql }}
{% endfor -%}
{% endfor -%}
