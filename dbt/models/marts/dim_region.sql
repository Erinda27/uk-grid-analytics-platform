{{
  config(
    materialized = 'table',
    description  = 'UK electricity regions — national plus 14 DNO distribution network operator regions. Used by carbon intensity data.'
  )
}}

-- Static dimension — regions do not change often.
-- DNO region IDs match the Carbon Intensity API regionid values.
SELECT
    region_id,
    region_name,
    dno_name,
    is_national
FROM (VALUES
    ('national', 'National (Great Britain)', 'National Grid ESO',  TRUE),
    ('1',  'North Scotland',         'SSE',                        FALSE),
    ('2',  'South Scotland',         'SP Energy Networks',         FALSE),
    ('3',  'North West England',     'Electricity North West',     FALSE),
    ('4',  'North East England',     'Northern Powergrid',         FALSE),
    ('5',  'Yorkshire',              'Northern Powergrid',         FALSE),
    ('6',  'North Wales & Merseyside', 'SP Energy Networks',       FALSE),
    ('7',  'South Wales',            'Western Power Distribution', FALSE),
    ('8',  'West Midlands',          'Western Power Distribution', FALSE),
    ('9',  'East Midlands',          'Western Power Distribution', FALSE),
    ('10', 'East England',           'UK Power Networks',          FALSE),
    ('11', 'South West England',     'Western Power Distribution', FALSE),
    ('12', 'South England',          'Scottish and Southern Electricity Networks', FALSE),
    ('13', 'London',                 'UK Power Networks',          FALSE),
    ('14', 'South East England',     'UK Power Networks',          FALSE)
) AS t(region_id, region_name, dno_name, is_national)
