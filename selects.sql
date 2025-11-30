/*
 * 1. Вывести распределение (количество) клиентов по сферам деятельности, 
 * отсортировав результат по убыванию количества. 
 */
select coalesce(job_industry_category, 'undefined'), count(customer_id)
  from customers
 group by coalesce(job_industry_category, 'undefined')
 order by count(customer_id) desc;

/*
 * 2. Найти общую сумму дохода (list_price*quantity) 
 * по всем подтвержденным заказам за каждый месяц 
 * по сферам деятельности клиентов. 
 * Отсортировать результат по году, месяцу и сфере деятельности.
 */

select date_trunc('month', o.order_date), c.job_industry_category, sum(oi.item_list_price_at_sale * oi.quantity)
  from order_items oi
  join orders o on o.order_id = oi.order_id 
  join customers c on c.customer_id  = o.customer_id
 where o.order_status = 'Approved'
   and coalesce(job_industry_category, 'n/a') <> 'n/a' 
 group by date_trunc('month', o.order_date), c.job_industry_category
 order by 1, 2;

/*
 * 3. Вывести количество уникальных онлайн-заказов для всех брендов 
 * в рамках подтвержденных заказов клиентов из сферы IT. 
 * Включить бренды, у которых нет онлайн-заказов от 
 * IT-клиентов, — для них должно быть указано количество 0.
 */
with it_orders as 
(
select distinct o.order_id, b.brand_id
  from order_items oi
  join orders o on o.order_id = oi.order_id 
  join products p on p.product_id  = oi.product_id 
  join brands b on b.brand_id = p.brand_id
  join customers c on c.customer_id = o.customer_id
 where o.order_status = 'Approved'
   and c.job_industry_category = 'IT'
)
select b.brand_name, count(distinct ito.order_id) 
  from brands b
  left join it_orders ito on ito.brand_id = b.brand_id
 group by b.brand_name;

/*
 * 4.Найти по всем клиентам: 
 * сумму всех заказов (общего дохода), максимум, минимум и количество заказов, а также среднюю сумму заказа по каждому клиенту. 
 * Отсортировать результат по убыванию суммы всех заказов и количества заказов. 
 * Выполнить двумя способами: используя только GROUP BY и используя только оконные функции. 
 * Сравнить результат.
 * 
 * Разница в округлениях
 */
with result_partition as 
(
select distinct
       c.customer_id,
       c.first_name,
       c.last_name,
       sum(oi.item_list_price_at_sale * oi.quantity) over (partition by c.customer_id) as avg_amount,
       avg(oi.item_list_price_at_sale * oi.quantity) over (partition by c.customer_id) as sum_amount
  from customers c 
  join orders o on c.customer_id = o.customer_id 
  join order_items oi on oi.order_id = o.order_id
),
result_group as (
select c.customer_id,
       c.first_name,
       c.last_name,
       sum(oi.item_list_price_at_sale * oi.quantity) as avg_amount,
       avg(oi.item_list_price_at_sale * oi.quantity) as sum_amount
  from customers c 
  join orders o on c.customer_id = o.customer_id 
  join order_items oi on oi.order_id = o.order_id
 group by c.customer_id, c.first_name, c.last_name
),
exceptions as (
select 'result_partition', * from result_partition
 except
select 'result_partition', * from result_group
 union all
select 'result_group', * from result_group
 except
select 'result_group', * from result_partition
)
select distinct p.avg_amount - g.avg_amount as avg_amount_delta, p.sum_amount - g.sum_amount as sum_amount_delta
  from result_partition p
  join result_group g on  p.customer_id  = g.customer_id;

/*
 * 5. Найти имена и фамилии клиентов с топ-3 минимальной и топ-3 максимальной суммой транзакций за весь период 
 * (учесть клиентов, у которых нет заказов, приняв их сумму транзакций за 0).
 */

with customer_amounts as (
select c.first_name 
     , c.last_name 
     , coalesce(sum(oi.item_list_price_at_sale * oi.quantity), 0) as sum_amount
  from customers c
  left join orders o on o.customer_id  = c.customer_id
  left join order_items oi on oi.order_id = o.order_id
 group by c.customer_id),
ranged_customers as (
select *
     , dense_RANK() over (order by sum_amount) as rn_asc
     , dense_RANK() over (order by sum_amount desc) as rn_desc
  from customer_amounts
  )
select first_name
     , last_name
     , case when rn_asc <= 3 
            then 'top-3 MIN SUM' 
       else 'top-3 MAX SUM' end as class
from ranged_customers where rn_asc <= 3 or rn_desc <= 3

/*
 * 6. Вывести только вторые транзакции клиентов (если они есть) 
 * с помощью оконных функций. 
 * Если у клиента меньше двух транзакций, он не должен попасть в результат.
 */
with orders_ranged as 
(
select c.customer_id
     , c.first_name 
     , c.last_name 
     , o.order_id
     , dense_RANK() over (partition by c.customer_id order by o.order_date) as rn
  from customers c
  join orders o on o.customer_id  = c.customer_id
  join order_items oi on oi.order_id = o.order_id
 )
 select first_name
      , last_name
      , order_id
   from orders_ranged 
  where rn = 2;


/*
 * 7. Вывести имена, фамилии и профессии клиентов, 
 * а также длительность максимального интервала (в днях) 
 * между двумя последовательными заказами. 
 * Исключить клиентов, у которых только один или меньше заказов.
 */

with orders_ranged as 
(
select c.customer_id
     , c.first_name 
     , c.last_name 
     , c.job_title 
     , o.order_date
     , o.order_id 
     , dense_RANK() over (partition by c.customer_id order by o.order_date) as rn
  from customers c
  join orders o on o.customer_id  = c.customer_id
  join order_items oi on oi.order_id = o.order_id
 )
 select or1.first_name
      , or1.last_name
      , or1.last_name
      , max(or2.order_date - or1.order_date) as max_duration
   from orders_ranged or1
   join orders_ranged or2 on or1.customer_id = or2.customer_id and or1.rn = or2.rn - 1
  group by or1.first_name, or1.last_name, or1.last_name;

/*
 * 8. Найти топ-5 клиентов (по общему доходу) в каждом сегменте благосостояния (wealth_segment). 
 * Вывести имя, фамилию, сегмент и общий доход. 
 * Если в сегменте менее 5 клиентов, вывести всех.
 */

with customer_amounts as 
(
select c.customer_id
     , c.first_name 
     , c.last_name 
     , c.job_industry_category 
     , coalesce(sum(oi.item_list_price_at_sale * oi.quantity), 0) as sum_amount
  from customers c
  left join orders o on o.customer_id  = c.customer_id
  left join order_items oi on oi.order_id = o.order_id
 group by c.customer_id 
),
ranged_customers as
(
select *
     , dense_RANK() over (partition by job_industry_category order by sum_amount desc) as top
  from customer_amounts
)
select * from ranged_customers where top <= 5;
