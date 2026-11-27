-- Reference tier ladder: 15/40/70/90 trips with 3/2/1/0 allowed complaints.
update levels set min_trips = 15, max_complaints = 3 where name = 'برونزي';
update levels set min_trips = 40, max_complaints = 2 where name = 'فضي';
update levels set min_trips = 70, max_complaints = 1 where name = 'ذهبي';
update levels set min_trips = 90, max_complaints = 0 where name = 'ماسي';
